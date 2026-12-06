-- A1 Mission 311 — Unified commercial public catalog (App ↔ FleaHub)
-- AD-311-01/02/03 + F-309-004 (guest PDP parity via hub_products_public)
--
-- Contract:
--   * Public commercial offer (products / lives / recorded) MUST NOT require
--     profiles.hub_published. Showcase/vitrine remains optional (hub_published).
--   * Public slug NEVER uses full_name/email/phone (no PII).
--   * Existing non-empty handles are NEVER rewritten.
--   * Private data RLS stays: no anon SELECT on profiles base table.
-- BATATA: minimal surface change; grants/security_invoker pattern preserved.

begin;

-- ---------------------------------------------------------------------------
-- 1) Safe public slug (no PII). Prefer claimed handle → suggested → stable u{id}.
-- ---------------------------------------------------------------------------
create or replace function public.batata_profile_public_slug(
  p_handle text,
  p_handle_suggested text,
  p_profile_id uuid
)
returns text
language sql
stable
set search_path to public, extensions
as $$
  select coalesce(
    nullif(public.batata_normalize_handle(coalesce(p_handle, '')), ''),
    nullif(public.batata_normalize_handle(coalesce(p_handle_suggested, '')), ''),
    case
      when p_profile_id is null then null
      else ('u' || left(replace(p_profile_id::text, '-', ''), 10))
    end
  );
$$;

comment on function public.batata_profile_public_slug(text, text, uuid) is
  'A1-311: public identity slug without PII (handle → handle_suggested → u{id10}).';

revoke all on function public.batata_profile_public_slug(text, text, uuid) from public;
grant execute on function public.batata_profile_public_slug(text, text, uuid)
  to anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2) Ensure handle only when empty (no rewrite). Optional claim for commercial.
-- ---------------------------------------------------------------------------
create or replace function public.batata_ensure_public_handle(p_profile_id uuid)
returns text
language plpgsql
security definer
set search_path to public
as $$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_current text;
  v_suggested text;
  v_candidate text;
  v_i int := 0;
  v_service boolean := false;
begin
  if p_profile_id is null then
    raise exception 'missing_profile';
  end if;

  v_service :=
    v_role in ('service_role', 'supabase_admin', 'postgres')
    or session_user in ('postgres', 'supabase_admin')
    or session_user like 'postgres.%'
    or current_user in ('postgres', 'supabase_admin')
    or current_user like 'postgres.%';

  if not v_service and (v_uid is null or v_uid <> p_profile_id) then
    raise exception 'not_allowed';
  end if;

  select nullif(trim(p.handle), ''), nullif(trim(p.handle_suggested), '')
    into v_current, v_suggested
  from public.profiles p
  where p.id = p_profile_id
  for update;

  if not found then
    raise exception 'profile_not_found';
  end if;

  if v_current is not null then
    return v_current; -- never rewrite
  end if;

  v_candidate := nullif(public.batata_normalize_handle(coalesce(v_suggested, '')), '');
  if v_candidate is not null
     and char_length(v_candidate) >= 3
     and v_candidate ~ '^[a-z0-9]([a-z0-9_-]{1,28}[a-z0-9])?$'
     and v_candidate !~ '--'
     and v_candidate !~ '__'
     and v_candidate !~ '^[0-9]+$'
     and not exists (
       select 1 from public.profiles x
       where x.handle = v_candidate and x.id <> p_profile_id
     ) then
    null; -- keep v_candidate
  else
    v_candidate := null;
  end if;

  if v_candidate is null then
    loop
      v_i := v_i + 1;
      v_candidate := 'u' || left(replace(p_profile_id::text, '-', ''), 10);
      if v_i > 1 then
        v_candidate := left(v_candidate || v_i::text, 30);
      end if;
      exit when not exists (
        select 1 from public.profiles x where x.handle = v_candidate
      );
      if v_i > 20 then
        v_candidate := 'u' || left(replace(gen_random_uuid()::text, '-', ''), 12);
        exit when not exists (
          select 1 from public.profiles x where x.handle = v_candidate
        );
      end if;
    end loop;
  end if;

  perform set_config('batata.handle_rpc', '1', true);

  update public.profiles
  set handle = v_candidate
  where id = p_profile_id
    and (handle is null or btrim(handle) = '');

  select handle into v_current from public.profiles where id = p_profile_id;
  return v_current;
end;
$$;

comment on function public.batata_ensure_public_handle(uuid) is
  'A1-311: fill empty handle only (suggested or u{id}); never rewrite existing; no PII.';

revoke all on function public.batata_ensure_public_handle(uuid) from public;
grant execute on function public.batata_ensure_public_handle(uuid)
  to authenticated, service_role;

-- Backfill ONLY commercial actors with empty handle (not indiscriminate).
do $$
declare
  r record;
begin
  for r in
    select p.id
    from public.profiles p
    where (p.handle is null or btrim(p.handle) = '')
      and (
        exists (
          select 1 from public.products pr
          where pr.seller_id = p.id
            and coalesce(pr.list_on_marketplace, false)
            and not coalesce(pr.is_draft, false)
            and not coalesce(pr.is_sold, false)
            and coalesce(pr.quantity, 0) > 0
        )
        or exists (
          select 1 from public.lives l
          where coalesce(l.seller_id, l.vendedor_id) = p.id
            and lower(trim(coalesce(l.status, ''))) in ('live', 'ended', 'scheduled')
        )
      )
  loop
    perform public.batata_ensure_public_handle(r.id);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- 3) Resolve handle: public identity ≠ optional showcase (hub_published).
-- ---------------------------------------------------------------------------
create or replace function public.batata_resolve_handle(p_handle text)
returns jsonb
language plpgsql
stable
security definer
set search_path to public
as $$
declare
  v_in text := public.batata_normalize_handle(p_handle);
  v_profile_id uuid;
  v_handle text;
  v_published boolean;
  v_redirect text;
  v_slug text;
begin
  if v_in = '' then
    return jsonb_build_object('found', false, 'error', 'not_found', 'http_status', 404);
  end if;

  select p.id, p.handle, coalesce(p.hub_published, false)
  into v_profile_id, v_handle, v_published
  from public.profiles p
  where p.handle = v_in
  limit 1;

  if v_profile_id is not null then
    return jsonb_build_object(
      'found', true,
      'profile_id', v_profile_id,
      'handle', v_handle,
      'hub_published', v_published,
      'redirect_to', null,
      'http_status', 200
    );
  end if;

  -- Stable auto slug / suggested (no full_name).
  select
    p.id,
    public.batata_profile_public_slug(p.handle, p.handle_suggested, p.id),
    coalesce(p.hub_published, false)
  into v_profile_id, v_slug, v_published
  from public.profiles p
  where public.batata_profile_public_slug(p.handle, p.handle_suggested, p.id) = v_in
  limit 1;

  if v_profile_id is not null then
    return jsonb_build_object(
      'found', true,
      'profile_id', v_profile_id,
      'handle', v_slug,
      'hub_published', v_published,
      'redirect_to', null,
      'http_status', 200
    );
  end if;

  select r.new_handle into v_redirect
  from public.profile_handle_redirects r
  where r.old_handle = v_in
    and (r.redirect_until is null or r.redirect_until > now())
  limit 1;

  if v_redirect is not null then
    select p.id, p.handle, coalesce(p.hub_published, false)
    into v_profile_id, v_handle, v_published
    from public.profiles p
    where p.handle = v_redirect
    limit 1;
    if v_profile_id is not null then
      return jsonb_build_object(
        'found', true,
        'profile_id', v_profile_id,
        'handle', v_handle,
        'redirect_to', v_redirect,
        'hub_published', v_published,
        'http_status', 301
      );
    end if;
  end if;

  return jsonb_build_object('found', false, 'error', 'not_found', 'http_status', 404);
end;
$$;

comment on function public.batata_resolve_handle(text) is
  'A1-311: resolve public identity by handle/slug; hub_published is showcase flag only.';

-- ---------------------------------------------------------------------------
-- 4) Favorites / reviews stats — commercial listability, not hub_published.
-- ---------------------------------------------------------------------------
create or replace function public.batata_product_is_favorite_allowed(p_product_id uuid)
returns boolean
language sql
stable
security definer
set search_path to public
as $$
  select exists (
    select 1
    from public.products pr
    where pr.id = p_product_id
      and coalesce(pr.list_on_marketplace, false) = true
      and coalesce(pr.is_draft, false) = false
      and coalesce(pr.is_sold, false) = false
      and coalesce(pr.quantity, 0) > 0
  );
$$;

create or replace function public.batata_hub_reviews_public_stats(p_seller_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to public
as $$
declare
  v_count bigint := 0;
  v_avg numeric := 0;
  v_d5 int := 0;
  v_d4 int := 0;
  v_d3 int := 0;
  v_d2 int := 0;
  v_d1 int := 0;
  v_ok boolean := false;
begin
  if p_seller_id is null then
    return jsonb_build_object(
      'ok', false,
      'error', 'missing_seller',
      'count', 0,
      'average', 0,
      'distribution', jsonb_build_object('5',0,'4',0,'3',0,'2',0,'1',0)
    );
  end if;

  -- Public seller identity exists (handle/slug) — showcase optional.
  select exists (
    select 1 from public.profiles p
    where p.id = p_seller_id
      and length(public.batata_profile_public_slug(p.handle, p.handle_suggested, p.id)) >= 2
  ) into v_ok;

  if not v_ok then
    return jsonb_build_object(
      'ok', true,
      'count', 0,
      'average', 0,
      'distribution', jsonb_build_object('5',0,'4',0,'3',0,'2',0,'1',0),
      'published', false
    );
  end if;

  select
    count(*)::bigint,
    coalesce(avg(r.stars)::numeric, 0),
    count(*) filter (where r.stars = 5)::int,
    count(*) filter (where r.stars = 4)::int,
    count(*) filter (where r.stars = 3)::int,
    count(*) filter (where r.stars = 2)::int,
    count(*) filter (where r.stars = 1)::int
  into v_count, v_avg, v_d5, v_d4, v_d3, v_d2, v_d1
  from public.reviews r
  where r.target_id = p_seller_id
    and coalesce(r.target_type, 'seller') = any (
      array['seller'::text, 'vendedor'::text, 'profile'::text]
    );

  return jsonb_build_object(
    'ok', true,
    'count', v_count,
    'average', round(v_avg, 2),
    'distribution', jsonb_build_object(
      '5', v_d5,
      '4', v_d4,
      '3', v_d3,
      '2', v_d2,
      '1', v_d1
    ),
    'published', true
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- 5) Live item stock: remove hub_published visitor gate only (body otherwise =
--    PROD 310.2). Broadcast / buyer-bag opacity unchanged.
-- ---------------------------------------------------------------------------
create or replace function public.batata_live_item_stock(p_live_item_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to public
as $$
declare
  v_li public.live_items%rowtype;
  v_live public.lives%rowtype;
  v_total integer;
  v_blocked integer := 0;
  v_blocked_orders integer := 0;
  v_blocked_cross_res integer := 0;
  v_reserved_accepted integer := 0;
  v_pending_bag integer := 0;
  v_sold_converted integer := 0;
  v_sold_orders integer := 0;
  v_available integer;
  v_product_id uuid;
  v_seller uuid;
  v_unit_price numeric;
  v_live_only boolean := false;
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_staff boolean := false;
  v_engine boolean := false;
  v_lineage uuid;
  v_buyer_bag boolean := false;
  v_broadcasting boolean := false;
begin
  -- C1-308: engine/service bypass visitor opacity.
  v_engine :=
    v_role in ('service_role', 'supabase_admin')
    or coalesce(current_setting('batata.allow_internal_order_cols', true), '') = '1'
    or coalesce(current_setting('batata.commerce_engine', true), '') = '1'
    or coalesce(current_setting('batata.commerce_confirm', true), '') = '1'
    or (
      coalesce(nullif(current_setting('request.jwt.claims', true), ''), '') = ''
      and session_user in ('postgres', 'supabase_admin')
    );
  if v_engine then
    v_staff := true;
  end if;

  select * into v_li from public.live_items where id = p_live_item_id;
  if v_li.id is null then
    return jsonb_build_object('ok', false, 'error', 'live_item_not_found');
  end if;

  select * into v_live from public.lives where id = v_li.live_id;
  v_seller := coalesce(v_live.seller_id, v_live.vendedor_id);
  v_lineage := coalesce(v_li.logical_item_id, v_li.id);
  v_broadcasting := public.batata_live_is_broadcasting(v_li.live_id);

  if v_uid is not null and v_seller is not null then
    v_staff := coalesce(v_staff, false)
      or public.batata_staff_has_permission(v_seller, 'can_manage_chat')
      or v_uid = v_seller;
  end if;

  if v_uid is not null then
    select exists (
      select 1
      from public.live_reservation_requests r
      where r.live_item_id = v_li.id
        and r.buyer_id = v_uid
        and r.status in ('pending', 'accepted')
    ) into v_buyer_bag;
  end if;

  -- A1-311: hub_published no longer gates stock visibility.
  if not coalesce(v_staff, false) then
    if not coalesce(v_buyer_bag, false) then
      if not coalesce(v_broadcasting, false)
         or lower(trim(coalesce(v_li.status, ''))) in (
           'paused', 'inactive', 'sold', 'reserved_full'
         ) then
        return jsonb_build_object('ok', false, 'error', 'live_item_not_found');
      end if;
      if lower(trim(coalesce(v_li.item_kind, ''))) = 'live_only'
         and coalesce(v_li.quantity, 0) <= 0 then
        return jsonb_build_object('ok', false, 'error', 'live_item_not_found');
      end if;
    end if;
  end if;

  v_live_only := lower(trim(coalesce(v_li.item_kind, ''))) = 'live_only';
  v_total := public.batata_live_item_total_qty(v_li.id);
  v_product_id := coalesce(v_li.product_id, v_li.checkout_product_id);

  if v_product_id is not null then
    select coalesce(sum(o.quantity), 0)::int into v_blocked_orders
    from public.orders o
    where o.product_id = v_product_id
      and coalesce(o.status, '') not in ('cancelado', 'cancelled', 'rejected', 'expired')
      and lower(trim(coalesce(o.status, ''))) in (
        'reservado', 'aguarda_confirmacao', 'pendente',
        'pedido_devolucao', 'em_devolucao'
      );

    select coalesce(sum(r.requested_qty), 0)::int into v_blocked_cross_res
    from public.live_reservation_requests r
    join public.live_items li2 on li2.id = r.live_item_id
    where public.batata_lrr_counts_in_cross_block(r.status, r.request_kind)
      and li2.id <> v_li.id
      and coalesce(li2.product_id, li2.checkout_product_id) = v_product_id;

    if v_live_only and v_lineage is not null then
      select coalesce(sum(r.requested_qty), 0)::int
      into v_blocked_cross_res
      from public.live_reservation_requests r
      join public.live_items li2 on li2.id = r.live_item_id
      where public.batata_lrr_counts_in_cross_block(r.status, r.request_kind)
        and li2.id <> v_li.id
        and (
          coalesce(li2.product_id, li2.checkout_product_id) = v_product_id
          or coalesce(li2.logical_item_id, li2.id) = v_lineage
        );
    end if;
  elsif v_live_only and v_lineage is not null then
    select coalesce(sum(r.requested_qty), 0)::int into v_blocked_cross_res
    from public.live_reservation_requests r
    join public.live_items li2 on li2.id = r.live_item_id
    where public.batata_lrr_counts_in_cross_block(r.status, r.request_kind)
      and li2.id <> v_li.id
      and coalesce(li2.logical_item_id, li2.id) = v_lineage;
  elsif v_seller is not null
    and v_li.ref_code is not null
    and trim(v_li.ref_code) <> '' then
    select coalesce(sum(r.requested_qty), 0)::int into v_blocked_cross_res
    from public.live_reservation_requests r
    join public.live_items li2 on li2.id = r.live_item_id
    join public.lives l2 on l2.id = li2.live_id
    where public.batata_lrr_counts_in_cross_block(r.status, r.request_kind)
      and li2.id <> v_li.id
      and lower(trim(li2.ref_code)) = lower(trim(v_li.ref_code))
      and coalesce(l2.seller_id, l2.vendedor_id) = v_seller;
  end if;

  v_blocked := v_blocked_orders + v_blocked_cross_res;

  select coalesce(sum(r.requested_qty), 0)::int into v_reserved_accepted
  from public.live_reservation_requests r
  where r.live_item_id = v_li.id
    and r.status = 'accepted'
    and not exists (
      select 1 from public.orders o
      where o.buyer_id = r.buyer_id
        and (
          public.batata_order_status_is_sold_fulfilled(o.status)
          or coalesce(o.stock_units_applied, 0) > 0
        )
        and (
          o.live_item_id = v_li.id
          or (
            o.live_id = v_li.live_id
            and v_product_id is not null
            and o.product_id = v_product_id
          )
        )
    );

  select coalesce(sum(r.requested_qty), 0)::int into v_pending_bag
  from public.live_reservation_requests r
  where r.live_item_id = v_li.id
    and r.status = 'pending'
    and r.source in ('fleaber_live', 'facebook_manual', 'helper_manual')
    and not exists (
      select 1 from public.orders o
      where o.buyer_id = r.buyer_id
        and o.live_item_id = v_li.id
        and (
          public.batata_order_status_is_sold_fulfilled(o.status)
          or coalesce(o.stock_units_applied, 0) > 0
        )
    );

  select coalesce(sum(r.requested_qty), 0)::int into v_sold_converted
  from public.live_reservation_requests r
  where r.live_item_id = v_li.id and r.status = 'converted';

  select coalesce(sum(o.quantity), 0)::int into v_sold_orders
  from public.orders o
  where (
      public.batata_order_status_is_sold_fulfilled(o.status)
      or coalesce(o.stock_units_applied, 0) > 0
    )
    and (
      o.live_item_id = v_li.id
      or (
        o.live_id = v_li.live_id
        and v_product_id is not null
        and o.product_id = v_product_id
      )
    );

  v_sold_converted := greatest(v_sold_converted, v_sold_orders);
  v_available := v_total - v_blocked - v_reserved_accepted;
  if v_live_only or v_product_id is null then
    v_available := v_available - v_sold_converted;
  elsif v_sold_converted >= greatest(v_total, 1) then
    v_available := 0;
  end if;
  if v_available < 0 then v_available := 0; end if;

  if v_li.product_id is not null then
    select coalesce(nullif(v_li.price, 0), p.price) into v_unit_price
    from public.products p where p.id = v_li.product_id;
  else
    v_unit_price := v_li.price;
  end if;

  return jsonb_build_object(
    'ok', true,
    'live_item_id', v_li.id,
    'live_id', v_li.live_id,
    'item_kind', v_li.item_kind,
    'product_id', v_li.product_id,
    'checkout_product_id', v_li.checkout_product_id,
    'ref_code', v_li.ref_code,
    'total_qty', v_total,
    'blocked_qty', v_blocked,
    'reserved_accepted_qty', v_reserved_accepted,
    'pending_bag_qty', v_pending_bag,
    'sold_converted_qty', v_sold_converted,
    'available_qty', v_available,
    'live_status', v_live.status,
    'price', v_unit_price
  );
end;
$$;

comment on function public.batata_live_item_stock(uuid) is
  'A1-311: live item stock; visitor opacity by broadcast/bag — not hub_published.';
-- ---------------------------------------------------------------------------
-- 6) Lives RLS: public live/ended independent of personal storefront showcase.
-- ---------------------------------------------------------------------------
drop policy if exists lives_select_feed_or_owner on public.lives;
create policy lives_select_feed_or_owner
  on public.lives
  for select
  to anon, authenticated
  using (
    (auth.uid() = seller_id)
    or (auth.uid() = vendedor_id)
    or (
      lower(trim(coalesce(status, ''))) = 'live'
      and coalesce(is_active, false) = true
    )
    or (lower(trim(coalesce(status, ''))) = 'ended')
    or (
      lower(trim(coalesce(status, ''))) = 'scheduled'
      and auth.uid() = coalesce(seller_id, vendedor_id)
    )
  );

comment on policy lives_select_feed_or_owner on public.lives is
  'A1-311: live+ended public without hub_published; scheduled owner-only.';

-- ---------------------------------------------------------------------------
-- 7) Public views — commercial catalog (showcase optional elsewhere).
--    hub_profiles_public STAYS showcase-only (hub_published=true).
-- ---------------------------------------------------------------------------
create or replace view public.hub_products_public
with (security_barrier = true, security_invoker = false)
as
select
  pr.id,
  pr.seller_id,
  public.batata_profile_public_slug(p.handle, p.handle_suggested, p.id) as seller_handle,
  pr.title,
  pr.price,
  pr.image_urls,
  pr.category,
  pr.state,
  pr.description,
  pr.ref_code,
  pr.clothing_size,
  pr.gender,
  pr.created_at,
  coalesce(pr.is_sold, false) as is_sold
from public.products pr
join public.profiles p on p.id = pr.seller_id
where coalesce(pr.list_on_marketplace, false) = true
  and coalesce(pr.is_sold, false) = false
  and coalesce(pr.is_draft, false) = false
  and public.batata_product_hub_sellable(pr.id) = true
  and coalesce(p.vacation_mode, false) is not true
  and length(public.batata_profile_public_slug(p.handle, p.handle_suggested, p.id)) >= 2;

comment on view public.hub_products_public is
  'A1-311: marketplace public catalog aligned with App; hub_published not required.';

create or replace view public.hub_lives_public
with (security_barrier = true, security_invoker = false)
as
select
  l.id,
  coalesce(l.seller_id, l.vendedor_id) as seller_id,
  public.batata_profile_public_slug(p.handle, p.handle_suggested, p.id) as seller_handle,
  l.title,
  l.status,
  coalesce(l.is_active, false) as is_active,
  case
    when lower(trim(coalesce(l.status, ''))) = 'live'
         and coalesce(l.is_active, false) = true
      then l.mux_playback_id
    else null::text
  end as mux_playback_id,
  case
    when lower(trim(coalesce(l.status, ''))) = 'ended'
      then l.mux_vod_playback_id
    else null::text
  end as mux_vod_playback_id,
  coalesce(l.viewer_count, 0) as viewer_count,
  l.went_live_at,
  l.created_at,
  l.publish_backend,
  l.cover_id
from public.lives l
join public.profiles p on p.id = coalesce(l.seller_id, l.vendedor_id)
where coalesce(p.vacation_mode, false) = false
  and length(public.batata_profile_public_slug(p.handle, p.handle_suggested, p.id)) >= 2
  and lower(trim(coalesce(l.status, ''))) = any (
    array['scheduled'::text, 'live'::text, 'ended'::text, 'cancelled'::text]
  );

comment on view public.hub_lives_public is
  'A1-311: lives/recorded public without hub_published showcase gate.';

create or replace view public.hub_lives_discovery_public
with (security_barrier = true, security_invoker = false)
as
select
  l.id,
  coalesce(l.seller_id, l.vendedor_id) as seller_id,
  public.batata_profile_public_slug(p.handle, p.handle_suggested, p.id) as seller_handle,
  null::text as seller_name, -- no PII
  nullif(trim(p.photo_url), '') as seller_photo_url,
  l.title,
  l.status,
  coalesce(l.is_active, false) as is_active,
  case
    when lower(trim(coalesce(l.status, ''))) = 'live'
         and coalesce(l.is_active, false) = true
      then l.mux_playback_id
    else null::text
  end as mux_playback_id,
  case
    when lower(trim(coalesce(l.status, ''))) = 'ended'
      then l.mux_vod_playback_id
    else null::text
  end as mux_vod_playback_id,
  coalesce(l.viewer_count, 0) as viewer_count,
  l.went_live_at,
  l.created_at,
  l.publish_backend,
  l.cover_id
from public.lives l
join public.profiles p on p.id = coalesce(l.seller_id, l.vendedor_id)
where coalesce(p.vacation_mode, false) = false
  and length(public.batata_profile_public_slug(p.handle, p.handle_suggested, p.id)) >= 2
  and (
    (
      lower(trim(coalesce(l.status, ''))) = 'live'
      and coalesce(l.is_active, false) = true
    )
    or (
      lower(trim(coalesce(l.status, ''))) = 'live'
      and coalesce(l.is_active, false) = false
      and (
        nullif(trim(coalesce(l.mux_vod_playback_id, '')), '') is not null
        or nullif(trim(coalesce(l.mux_playback_id, '')), '') is not null
      )
    )
    or lower(trim(coalesce(l.status, ''))) = 'ended'
  );

comment on view public.hub_lives_discovery_public is
  'A1-311: discovery lives/gravados without hub_published; seller_name nulled (no PII).';

-- Dependent item views keep filters; rebind to updated live views.
create or replace view public.hub_live_items_public
with (security_barrier = true, security_invoker = false)
as
select
  li.id,
  li.live_id,
  hl.seller_id,
  hl.seller_handle,
  li.ref_code,
  li.title,
  li.photo_url,
  li.price,
  coalesce(li.is_active, false) as is_active,
  li.status,
  li.item_kind,
  li.clothing_size,
  li.gender,
  li.created_at
from public.live_items li
join public.hub_lives_public hl on hl.id = li.live_id
where lower(trim(coalesce(hl.status, ''))) = any (array['live'::text, 'ended'::text])
  and (
    lower(trim(coalesce(hl.status, ''))) = 'ended'
    or coalesce(hl.is_active, false) = true
  )
  and lower(trim(coalesce(li.status, ''))) <> all (
    array['paused'::text, 'inactive'::text, 'sold'::text, 'reserved_full'::text]
  )
  and (
    lower(trim(coalesce(li.item_kind, ''))) = 'marketplace_product'
    or coalesce(li.quantity, 0) > 0
  )
  and (
    lower(trim(coalesce(hl.status, ''))) = 'ended'
    or coalesce((public.batata_live_item_stock(li.id) ->> 'available_qty')::integer, 0) > 0
  );

create or replace view public.hub_live_items_discovery_public
with (security_barrier = true, security_invoker = false)
as
select
  li.id,
  li.live_id,
  hl.seller_id,
  hl.seller_handle,
  li.ref_code,
  li.title,
  li.photo_url,
  li.price,
  coalesce(li.is_active, false) as is_active,
  li.status,
  li.item_kind,
  li.clothing_size,
  li.gender,
  li.created_at
from public.live_items li
join public.hub_lives_discovery_public hl on hl.id = li.live_id
where lower(trim(coalesce(hl.status, ''))) = any (array['live'::text, 'ended'::text])
  and (
    lower(trim(coalesce(hl.status, ''))) = 'ended'
    or coalesce(hl.is_active, false) = true
  )
  and lower(trim(coalesce(li.status, ''))) <> all (
    array['paused'::text, 'inactive'::text, 'sold'::text, 'reserved_full'::text]
  )
  and (
    lower(trim(coalesce(li.item_kind, ''))) = 'marketplace_product'
    or coalesce(li.quantity, 0) > 0
  )
  and (
    lower(trim(coalesce(hl.status, ''))) = 'ended'
    or coalesce((public.batata_live_item_stock(li.id) ->> 'available_qty')::integer, 0) > 0
  );

-- Reviews: public for any seller with public slug (not showcase-only).
create or replace view public.hub_reviews_public
with (security_barrier = true, security_invoker = false)
as
select
  r.id,
  r.target_id,
  r.target_type,
  r.stars,
  r.comment,
  r.created_at,
  coalesce(r.is_automatic, false) as is_automatic,
  case
    when coalesce(r.is_automatic, false) then 'Avaliação automática'::text
    else 'Compradora verificada'::text
  end as author_display
from public.reviews r
join public.profiles sp on sp.id = r.target_id
where coalesce(r.target_type, 'seller') = any (
  array['seller'::text, 'vendedor'::text, 'profile'::text]
)
  and length(public.batata_profile_public_slug(sp.handle, sp.handle_suggested, sp.id)) >= 2;

comment on view public.hub_reviews_public is
  'A1-311: public seller reviews without hub_published; author anonymized (no buyer PII).';

-- Discovery profiles: commercial actors OR showcase; expose hub_published for clients.
create or replace view public.hub_profiles_discovery_public
with (security_barrier = true, security_invoker = false)
as
select
  p.id,
  public.batata_profile_public_slug(p.handle, p.handle_suggested, p.id) as handle,
  null::text as full_name,
  p.photo_url,
  p.location,
  p.is_live,
  p.next_live,
  p.last_live,
  p.total_lives,
  coalesce(p.vacation_mode, false) as vacation_mode,
  p.phone_verified_at is not null as phone_verified,
  coalesce(p.external_payments_enabled, false) as external_payments_enabled,
  coalesce(vs.total_seguidores, 0::bigint)::integer as follower_count,
  nullif(trim(both from p.hub_bio), '') as hub_bio,
  coalesce(p.hub_published, false) as hub_published
from public.profiles p
left join public.v_seguidores_stats vs on vs.profile_id = p.id
where length(public.batata_profile_public_slug(p.handle, p.handle_suggested, p.id)) >= 2
  and coalesce(p.vacation_mode, false) = false
  and (
    coalesce(p.hub_published, false) = true
    or exists (
      select 1 from public.products pr
      where pr.seller_id = p.id
        and coalesce(pr.list_on_marketplace, false)
        and not coalesce(pr.is_draft, false)
        and not coalesce(pr.is_sold, false)
        and public.batata_product_hub_sellable(pr.id)
    )
    or exists (
      select 1 from public.lives l
      where coalesce(l.seller_id, l.vendedor_id) = p.id
        and lower(trim(coalesce(l.status, ''))) in ('live', 'ended')
    )
  );

comment on view public.hub_profiles_discovery_public is
  'A1-311: commercial or showcase profiles; full_name nulled; hub_published optional flag.';

-- Showcase directory unchanged (optional vitrines).
comment on view public.hub_profiles_public is
  'Showcase/vitrine directory (hub_published=true + handle). Commercial catalog does not require this.';

-- Grants (idempotent)
grant select on public.hub_products_public to anon, authenticated;
grant select on public.hub_lives_public to anon, authenticated;
grant select on public.hub_lives_discovery_public to anon, authenticated;
grant select on public.hub_live_items_public to anon, authenticated;
grant select on public.hub_live_items_discovery_public to anon, authenticated;
grant select on public.hub_reviews_public to anon, authenticated;
grant select on public.hub_profiles_discovery_public to anon, authenticated;
grant select on public.hub_profiles_public to anon, authenticated;

grant execute on function public.batata_resolve_handle(text) to anon, authenticated, service_role;
grant execute on function public.batata_product_is_favorite_allowed(uuid) to anon, authenticated, service_role;
grant execute on function public.batata_hub_reviews_public_stats(uuid) to anon, authenticated, service_role;
grant execute on function public.batata_live_item_stock(uuid) to anon, authenticated, service_role;

notify pgrst, 'reload schema';

commit;
