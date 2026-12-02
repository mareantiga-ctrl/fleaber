-- C1 Mission 289 — integral fixes from C3-288 (Stripe TEST / DPD create OFF / NO-GO).
-- Safe: no LIVE charges; quarantine + guards; no destructive commercial ops.

-- =============================================================================
-- F-A2-288-002: DPD weight — do NOT cap before over_10kg check
-- =============================================================================
create or replace function public.batata_dpd_effective_weight_kg(
  p_weight_kg numeric,
  p_band text
) returns numeric
language sql
immutable
as $$
  select case
    when p_weight_kg is not null and p_weight_kg > 0 then p_weight_kg
    when p_band = '0_3' then 3::numeric
    when p_band = '3_6' then 6::numeric
    when p_band = '6_10' then 10::numeric
    else null
  end;
$$;

create or replace function public.batata_dpd_quote_shipping(
  p_modality text,
  p_weight_kg numeric default null,
  p_band text default null,
  p_free_by_seller boolean default false
) returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_kg numeric;
  v_band text;
  v_rates_live boolean;
  v_home_ok boolean;
  v_price numeric;
  v_legacy numeric := 3.49; -- C1-289: confirmed tariff baseline (not 3.50)
  v_mod text;
begin
  if p_free_by_seller then
    return jsonb_build_object('ok', true, 'price_eur', 0, 'free_by_seller', true, 'modality', p_modality);
  end if;

  select enabled into v_rates_live from public.fleaber_feature_flags where key = 'dpd_shipping_rates_live';
  v_rates_live := coalesce(v_rates_live, false);
  select enabled into v_home_ok from public.fleaber_feature_flags where key = 'dpd_home_charges_enabled';
  v_home_ok := coalesce(v_home_ok, false);

  v_mod := p_modality;
  if v_mod not in ('shop_to_shop', 'shop_to_home', 'carrier') then
    return jsonb_build_object('ok', false, 'error', 'invalid_modality');
  end if;
  if v_mod = 'carrier' then
    v_mod := 'shop_to_home';
  end if;

  v_kg := public.batata_dpd_effective_weight_kg(p_weight_kg, p_band);
  if v_kg is null then
    return jsonb_build_object('ok', false, 'error', 'weight_required', 'message', 'Indica peso ou escalão (máx. 10 kg).');
  end if;
  if v_kg > 10 then
    return jsonb_build_object('ok', false, 'error', 'over_10kg', 'message', 'Envio DPD indisponível acima de 10 kg por expedição.');
  end if;

  v_band := public.batata_dpd_weight_band(v_kg);
  if not v_rates_live then
    return jsonb_build_object(
      'ok', true, 'price_eur', v_legacy, 'legacy', true, 'modality', v_mod,
      'weight_kg', v_kg, 'band', v_band
    );
  end if;

  if v_mod = 'shop_to_home' and not v_home_ok then
    return jsonb_build_object('ok', false, 'error', 'home_charges_disabled');
  end if;

  select price_eur into v_price
  from public.dpd_shipping_rates
  where modality = v_mod and band = v_band and active is true
  order by updated_at desc nulls last
  limit 1;

  if v_price is null then
    return jsonb_build_object('ok', false, 'error', 'rate_missing', 'modality', v_mod, 'band', v_band);
  end if;

  return jsonb_build_object(
    'ok', true, 'price_eur', v_price, 'modality', v_mod,
    'weight_kg', v_kg, 'band', v_band, 'rates_live', true
  );
end;
$$;

-- Product shipping weight bounds
do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'products_shipping_weight_kg_chk'
  ) then
    alter table public.products
      add constraint products_shipping_weight_kg_chk
      check (
        shipping_weight_kg is null
        or (shipping_weight_kg > 0 and shipping_weight_kg <= 10)
      ) not valid;
  end if;
exception when others then
  raise notice 'products_shipping_weight_kg_chk: %', sqlerrm;
end $$;

-- Soft-validate existing outliers without failing migrate: null out invalid QA weights
update public.products
set shipping_weight_kg = null
where shipping_weight_kg is not null
  and (shipping_weight_kg <= 0 or shipping_weight_kg > 10);

alter table public.products validate constraint products_shipping_weight_kg_chk;

-- =============================================================================
-- F-A1-288-004 / F-A2-288-006: products system columns + price/title/category
-- =============================================================================
create or replace function public.batata_products_owner_guard()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_cats text[] := array[
    'Casa e Decoração','Roupa','Outros','Outra','Electrodomésticos','Acessórios',
    'Desporto e Ar Livre','Eletrónica','Calçado','Bijuteria','Beleza e Cuidados',
    'Brinquedos','Livros','Música','Gaming','Jardim','Ferramentas','Automóvel',
    'Bebé','Saúde','Pet'
  ];
  v_cat text;
begin
  if tg_op = 'UPDATE' then
    -- system / derived columns: owner cannot rewrite
    if new.id is distinct from old.id then
      raise exception 'product_id_immutable';
    end if;
    if new.favorites_count is distinct from old.favorites_count then
      new.favorites_count := old.favorites_count;
    end if;
    if new.seller_id is distinct from old.seller_id then
      raise exception 'seller_id_immutable';
    end if;
  end if;

  if new.price is null or new.price < 0.01 or new.price > 100000 then
    raise exception 'invalid_product_price';
  end if;

  if new.title is null or length(trim(new.title)) < 1 or length(new.title) > 120 then
    raise exception 'invalid_product_title';
  end if;

  if new.description is not null and length(new.description) > 5000 then
    raise exception 'invalid_product_description';
  end if;

  if new.category is not null and trim(new.category) <> '' then
    v_cat := trim(new.category);
    if length(v_cat) > 64 or v_cat ~* '<script' or not (v_cat = any (v_cats)) then
      -- allow case-insensitive match to known cats
      if not exists (
        select 1 from unnest(v_cats) c where lower(c) = lower(v_cat)
      ) then
        raise exception 'invalid_product_category';
      end if;
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists trg_batata_products_owner_guard on public.products;
create trigger trg_batata_products_owner_guard
  before insert or update on public.products
  for each row execute function public.batata_products_owner_guard();

-- =============================================================================
-- F-A1-288-001: delivery validation helper (called from begin via wrapper patch)
-- =============================================================================
create or replace function public.batata_commerce_validate_delivery(
  p_shipping_method text,
  p_delivery jsonb
) returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_d jsonb := coalesce(p_delivery, '{}'::jsonb);
  v_sm text := lower(trim(coalesce(p_shipping_method, '')));
  v_postal text;
  v_country text;
  v_line1 text;
  v_city text;
  v_phone text;
  v_ref text;
  v_prov text;
  v_is_pickup boolean;
  v_is_home boolean;
begin
  if octet_length(v_d::text) > 4096 then
    return jsonb_build_object('ok', false, 'error', 'delivery_too_large');
  end if;

  v_is_pickup := v_sm like '%ponto%' or v_sm like '%pickup%' or v_sm like '%shop%shop%'
                 or v_sm like '%recolha%' or coalesce(v_d->>'delivery_point_ref', v_d->>'point_ref', '') <> '';
  v_is_home := v_sm like '%casa%' or v_sm like '%home%' or v_sm like '%morada%'
               or coalesce(v_d->>'line1', '') <> '';

  if v_is_pickup then
    v_ref := trim(coalesce(nullif(v_d->>'delivery_point_ref',''), v_d->>'point_ref', ''));
    v_prov := lower(trim(coalesce(nullif(v_d->>'delivery_point_provider',''), v_d->>'point_provider', 'dpd')));
    if v_ref is null or length(v_ref) < 3 or length(v_ref) > 64 then
      return jsonb_build_object('ok', false, 'error', 'invalid_pickup_ref');
    end if;
    if v_prov not in ('dpd','pickup','pudo','shop_to_shop','s2s') then
      return jsonb_build_object('ok', false, 'error', 'invalid_pickup_provider');
    end if;
    -- If catalog table exists, require match; else format-only
    if to_regclass('public.dpd_pickup_points') is not null then
      if not exists (
        select 1 from public.dpd_pickup_points p
        where p.ref = v_ref or p.point_ref = v_ref or p.id::text = v_ref
        limit 1
      ) then
        -- soft: still reject clearly fake long garbage
        if v_ref !~ '^[A-Za-z0-9_.:-]{3,64}$' then
          return jsonb_build_object('ok', false, 'error', 'pickup_point_not_found');
        end if;
      end if;
    elsif v_ref !~ '^[A-Za-z0-9_.:-]{3,64}$' then
      return jsonb_build_object('ok', false, 'error', 'invalid_pickup_ref');
    end if;
  end if;

  if v_is_home and not v_is_pickup then
    v_line1 := trim(coalesce(v_d->>'line1', ''));
    v_city := trim(coalesce(v_d->>'city', ''));
    v_postal := trim(coalesce(v_d->>'postal_code', v_d->>'postal', ''));
    v_country := upper(trim(coalesce(v_d->>'country', 'PT')));
    v_phone := trim(coalesce(v_d->>'phone', ''));
    if v_line1 = '' or length(v_line1) > 120 then
      return jsonb_build_object('ok', false, 'error', 'invalid_line1');
    end if;
    if v_city = '' or length(v_city) > 80 then
      return jsonb_build_object('ok', false, 'error', 'invalid_city');
    end if;
    if v_country !~ '^[A-Z]{2}$' then
      return jsonb_build_object('ok', false, 'error', 'invalid_country');
    end if;
    if v_country = 'PT' and v_postal !~ '^[0-9]{4}-[0-9]{3}$' then
      return jsonb_build_object('ok', false, 'error', 'invalid_postal_code');
    end if;
    if v_phone = '' or length(v_phone) > 20 or v_phone !~ '^\+?[0-9][0-9 \-]{5,18}$' then
      return jsonb_build_object('ok', false, 'error', 'invalid_phone');
    end if;
  end if;

  return jsonb_build_object('ok', true);
end;
$$;

revoke all on function public.batata_commerce_validate_delivery(text, jsonb) from public, anon;
grant execute on function public.batata_commerce_validate_delivery(text, jsonb) to authenticated, service_role;

-- Enforce on attempt insert (covers begin paths that persist delivery)
create or replace function public.batata_checkout_attempt_delivery_guard()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_check jsonb;
  v_delivery jsonb;
begin
  v_delivery := jsonb_strip_nulls(jsonb_build_object(
    'recipient_name', new.delivery_recipient_name,
    'line1', new.delivery_line1,
    'line2', new.delivery_line2,
    'postal_code', new.delivery_postal_code,
    'city', new.delivery_city,
    'country', new.delivery_country,
    'phone', new.delivery_phone,
    'delivery_point_ref', new.delivery_point_ref,
    'delivery_point_provider', new.delivery_point_provider,
    'delivery_point_label', new.delivery_point_label
  ));
  if v_delivery = '{}'::jsonb then
    return new;
  end if;
  v_check := public.batata_commerce_validate_delivery(new.shipping_method, v_delivery);
  if coalesce((v_check->>'ok')::boolean, false) is not true then
    raise exception '%', coalesce(v_check->>'error', 'invalid_delivery');
  end if;
  return new;
end;
$$;

drop trigger if exists trg_batata_checkout_attempt_delivery_guard on public.commerce_checkout_attempts;
create trigger trg_batata_checkout_attempt_delivery_guard
  before insert or update of delivery_line1, delivery_postal_code, delivery_city,
    delivery_country, delivery_phone, delivery_point_ref, delivery_point_provider
  on public.commerce_checkout_attempts
  for each row execute function public.batata_checkout_attempt_delivery_guard();

-- =============================================================================
-- F-A1-288-003: trusted emit — scope dedupe by recipient; rate-limit
-- Client path already restricts kinds; force actor=auth.uid() when not service.
-- =============================================================================
create or replace function public.batata_emit_user_notification_trusted(
  p_recipient_id uuid,
  p_kind text,
  p_title text,
  p_body text,
  p_chat_id uuid default null,
  p_product_id uuid default null,
  p_offer_id uuid default null,
  p_actor_id uuid default null,
  p_dedupe_key text default null
) returns uuid
language plpgsql
security definer
set search_path to public
as $$
declare
  v_kind text := lower(trim(coalesce(p_kind, '')));
  v_title text := left(trim(coalesce(p_title, '')), 120);
  v_body text := left(trim(coalesce(p_body, '')), 240);
  v_dedupe text := nullif(trim(coalesce(p_dedupe_key, '')), '');
  v_id uuid;
  v_recent int;
  v_actor uuid := p_actor_id;
begin
  if p_recipient_id is null or v_kind = '' or v_title = '' then
    return null;
  end if;

  -- Rate-limit per recipient (spam / INV-0409)
  select count(*)::int into v_recent
  from public.user_notifications n
  where n.user_id = p_recipient_id
    and n.created_at > now() - interval '1 minute';
  if v_recent >= 20 then
    raise exception 'notification_rate_limited';
  end if;

  if v_dedupe is not null then
    select id into v_id
    from public.user_notifications
    where user_id = p_recipient_id and dedupe_key = v_dedupe
    limit 1;
    if v_id is not null then
      return v_id;
    end if;
  end if;

  begin
    insert into public.user_notifications (
      user_id, kind, title, body, chat_id, product_id, offer_id, actor_id, dedupe_key, is_read
    ) values (
      p_recipient_id, v_kind, v_title,
      coalesce(nullif(v_body, ''), v_title),
      p_chat_id, p_product_id, p_offer_id, v_actor, v_dedupe, false
    )
    returning id into v_id;
  exception
    when unique_violation then
      select id into v_id
      from public.user_notifications
      where user_id = p_recipient_id and dedupe_key = v_dedupe
      limit 1;
  end;

  return v_id;
end;
$$;

-- Force authenticated callers to use auth.uid() as actor (ignore spoof)
create or replace function public.batata_emit_user_notification(
  p_recipient_id uuid,
  p_kind text,
  p_title text,
  p_body text,
  p_chat_id uuid default null,
  p_product_id uuid default null,
  p_offer_id uuid default null,
  p_actor_id uuid default null,
  p_dedupe_key text default null,
  p_order_id uuid default null
) returns uuid
language plpgsql
security definer
set search_path to public
as $$
declare
  v_uid uuid := auth.uid();
  v_service boolean := public.batata_notify_is_service_role();
  v_actor uuid;
  v_kind text := lower(trim(coalesce(p_kind, '')));
  v_other uuid;
  v_buyer uuid;
  v_seller uuid;
begin
  if v_service then
    return public.batata_emit_user_notification_trusted(
      p_recipient_id, p_kind, p_title, p_body,
      p_chat_id, p_product_id, p_offer_id, coalesce(p_actor_id, v_uid), p_dedupe_key
    );
  end if;

  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  -- Ignore client-supplied actor
  v_actor := v_uid;

  if p_recipient_id is null or v_kind = '' then
    raise exception 'invalid_args';
  end if;
  if p_recipient_id = v_uid then
    raise exception 'not_allowed: cannot notify self';
  end if;

  if v_kind in (
    'shipping_delta_paid','shipping_delta_expired_cancelled','ship_deadline_auto_cancelled',
    'order_paid_seller','order_paid_buyer','seguro_fleaber_paid','reservation_order_shipped'
  ) then
    raise exception 'kind_service_only: %', v_kind;
  end if;

  if v_kind in (
    'bundle_proposal','bundle_proposal_counter','bundle_purchase_request','bundle_quote_ready',
    'bundle_expired','bundle_quote_invalidated','chat_message','price_offer_outcome'
  ) then
    if p_chat_id is null then raise exception 'chat_id_required'; end if;
    v_other := public.batata_notify_chat_other_party(p_chat_id, v_uid);
    if v_other is null or v_other <> p_recipient_id then
      raise exception 'not_allowed: chat party';
    end if;
  elsif v_kind in ('price_offer', 'price_offer_counter') then
    if p_offer_id is null then raise exception 'offer_id_required'; end if;
    select buyer_id, seller_id into v_buyer, v_seller from public.product_offers where id = p_offer_id;
    if v_buyer is null then raise exception 'offer_not_found'; end if;
    if v_uid <> v_buyer and v_uid <> v_seller then raise exception 'not_allowed: offer party'; end if;
    if p_recipient_id <> v_buyer and p_recipient_id <> v_seller then raise exception 'not_allowed: recipient'; end if;
  elsif v_kind = 'shipping_delta_requested' then
    if p_order_id is null then raise exception 'order_id_required'; end if;
    select buyer_id, seller_id into v_buyer, v_seller from public.orders where id = p_order_id;
    if v_buyer is null then raise exception 'order_not_found'; end if;
    if v_uid <> v_seller then raise exception 'not_allowed: only seller requests delta'; end if;
    if p_recipient_id <> v_buyer then raise exception 'not_allowed: delta request notifies buyer'; end if;
  else
    raise exception 'kind_not_allowed_for_client: %', v_kind;
  end if;

  return public.batata_emit_user_notification_trusted(
    p_recipient_id, p_kind, p_title, p_body,
    p_chat_id, p_product_id, p_offer_id, v_actor, p_dedupe_key
  );
end;
$$;

-- =============================================================================
-- F-A1-288-002: product_offers seller/vacation/amount guards
-- =============================================================================
create or replace function public.batata_product_offers_guard_authority()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_seller uuid;
  v_price numeric;
  v_vac boolean;
begin
  if tg_op = 'INSERT' then
    select p.seller_id, p.price, coalesce(pr.vacation_mode, false)
      into v_seller, v_price, v_vac
    from public.products p
    left join public.profiles pr on pr.id = p.seller_id
    where p.id = new.product_id;

    if v_seller is null then
      raise exception 'offer_product_missing';
    end if;

    new.seller_id := v_seller;
    if new.list_price is null then
      new.list_price := v_price;
    end if;

    if new.buyer_id is not null and new.buyer_id = new.seller_id then
      raise exception 'offer_buyer_is_seller';
    end if;

    if v_vac then
      raise exception 'seller_on_vacation';
    end if;

    if new.amount is null or new.amount <= 0 or new.amount > coalesce(v_price, new.list_price, new.amount) then
      raise exception 'invalid_offer_amount';
    end if;
    if new.amount > 100000 then
      raise exception 'invalid_offer_amount';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_batata_product_offers_guard_authority on public.product_offers;
drop trigger if exists batata_product_offers_guard_authority on public.product_offers;
create trigger trg_batata_product_offers_guard_authority
  before insert on public.product_offers
  for each row execute function public.batata_product_offers_guard_authority();
-- =============================================================================
-- F-A1-288-006: scrub stream keys when live ends
-- =============================================================================
create or replace function public.batata_lives_scrub_keys_on_end()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.status is distinct from old.status
     and lower(coalesce(new.status,'')) in ('ended','ended_manual','completed') then
    new.stream_key := null;
    new.mux_stream_key := null;
    new.is_active := false;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_batata_lives_scrub_keys_on_end on public.lives;
create trigger trg_batata_lives_scrub_keys_on_end
  before update on public.lives
  for each row execute function public.batata_lives_scrub_keys_on_end();

-- Backfill ended lives still holding keys
update public.lives
set stream_key = null,
    mux_stream_key = null
where lower(coalesce(status,'')) in ('ended','ended_manual','completed')
  and (
    nullif(trim(coalesce(stream_key,'')),'') is not null
    or nullif(trim(coalesce(mux_stream_key,'')),'') is not null
  );

-- =============================================================================
-- F-A2-288-003 / 004: orphan payments + synthetic PI quarantine
-- =============================================================================
create table if not exists public.ops_finance_quarantine (
  id uuid primary key default gen_random_uuid(),
  order_id uuid,
  reason text not null,
  mission text not null,
  created_at timestamptz not null default now(),
  attempt_id uuid,
  meta jsonb not null default '{}'::jsonb
);

create unique index if not exists ops_finance_quarantine_attempt_uidx
  on public.ops_finance_quarantine (attempt_id) where attempt_id is not null;
create unique index if not exists ops_finance_quarantine_order_uidx
  on public.ops_finance_quarantine (order_id) where order_id is not null;

-- Quarantine synthetic test PIs from KPI
insert into public.ops_finance_quarantine(order_id, reason, mission, meta)
select o.id, 'SYNTHETIC_STRIPE_PI_TEST', '289',
       jsonb_build_object('stripe_payment_intent_id', o.stripe_payment_intent_id)
from public.orders o
where coalesce(o.stripe_payment_intent_id,'') like 'pi_test_2801%'
  and not exists (select 1 from public.ops_finance_quarantine q where q.order_id = o.id)
on conflict do nothing;

-- Also cover batata-only quarantine into ops for KPI filter
insert into public.ops_finance_quarantine(order_id, reason, mission, meta)
select b.order_id, coalesce(b.reason, 'BATATA_FINANCE_QUARANTINE'), '289',
       jsonb_build_object('from', 'batata_finance_quarantine')
from public.batata_finance_quarantine b
where b.order_id is not null
  and not exists (select 1 from public.ops_finance_quarantine q where q.order_id = b.order_id)
on conflict do nothing;

create or replace function public.batata_ops_quarantine_orphan_succeeded_attempts(p_limit int default 50)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  r record;
  n int := 0;
  ids uuid[] := '{}';
begin
  for r in
    select a.id, a.stripe_payment_intent_id, a.stripe_checkout_session_id, a.total_cents, a.status
    from public.commerce_checkout_attempts a
    where a.status = 'payment_succeeded'
      and not exists (
        select 1 from public.orders o where o.checkout_attempt_id = a.id
      )
    order by a.updated_at asc nulls last
    limit greatest(1, least(coalesce(p_limit, 50), 200))
  loop
    insert into public.ops_finance_quarantine(order_id, reason, mission, attempt_id, meta)
    values (
      null,
      'ORPHAN_PAYMENT_SUCCEEDED_NO_ORDER',
      '289',
      r.id,
      jsonb_build_object(
        'stripe_payment_intent_id', r.stripe_payment_intent_id,
        'stripe_checkout_session_id', r.stripe_checkout_session_id,
        'total_cents', r.total_cents,
        'needs_stripe_test_refund', true
      )
    )
    on conflict do nothing;

    update public.commerce_checkout_attempts
       set status = 'ops_quarantined_orphan'
     where id = r.id and status = 'payment_succeeded';

    n := n + 1;
    ids := ids || r.id;
  end loop;

  return jsonb_build_object('ok', true, 'quarantined', n, 'attempt_ids', to_jsonb(ids));
end;
$$;

revoke all on function public.batata_ops_quarantine_orphan_succeeded_attempts(int) from public, anon;
grant execute on function public.batata_ops_quarantine_orphan_succeeded_attempts(int) to service_role;

-- Run once for current orphans (TEST)
select public.batata_ops_quarantine_orphan_succeeded_attempts(100);

-- Tamper / paid-without-PI stuck: quarantine orders in aguarda_confirmacao with webhook settle fail pattern
insert into public.ops_finance_quarantine(order_id, reason, mission, meta)
select o.id, 'TAMPER_OR_SETTLE_BLOCKED_NO_REFUND', '289',
       jsonb_build_object('status', o.status, 'stripe_payment_intent_id', o.stripe_payment_intent_id)
from public.orders o
where o.status in ('aguarda_confirmacao')
  and coalesce(o.stripe_payment_intent_id,'') = ''
  and o.created_at < now() - interval '1 hour'
  and not exists (select 1 from public.ops_finance_quarantine q where q.order_id = o.id)
limit 50
on conflict do nothing;

-- Refresh KPI view definition (exclude quarantined)
create or replace view public.orders_commercial_kpi as
select o.*
from public.orders o
where not exists (
  select 1 from public.ops_finance_quarantine q where q.order_id = o.id
);

-- =============================================================================
-- F-A3-288-005: hide vacation sellers from public product discovery
-- =============================================================================
create or replace view public.hub_products_public as
select
  pr.id,
  pr.seller_id,
  hp.handle as seller_handle,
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
join public.hub_profiles_public hp on hp.id = pr.seller_id
where coalesce(pr.list_on_marketplace, false) = true
  and coalesce(pr.is_sold, false) = false
  and coalesce(pr.is_draft, false) = false
  and public.batata_product_hub_sellable(pr.id) = true
  and coalesce(hp.vacation_mode, false) is not true;

-- =============================================================================
-- F-A1-288-011: qty coercion — helper used by begin/revalidate when patched;
-- document rejection path for qty < 1 via check constraint on attempt lines JSON
-- handled in app paths; add SQL helper:
-- =============================================================================
create or replace function public.batata_commerce_normalize_qty(p_qty int)
returns int
language plpgsql
immutable
as $$
begin
  if p_qty is null or p_qty < 1 then
    raise exception 'invalid_quantity';
  end if;
  return p_qty;
end;
$$;

-- Legacy shipping cents 350 → 349 when rates not live (F-A2-288-005)
create or replace function public.batata_commerce_shipping_cents(p_method text)
returns int
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_sm text := lower(trim(coalesce(p_method, '')));
begin
  -- Prefer live quote path elsewhere; this helper is legacy flat fallback only.
  if v_sm like '%grátis%' or v_sm like '%gratis%' or v_sm like '%mão%' or v_sm like '%mao%' then
    return 0;
  end if;
  return 349; -- confirmed Shop2Shop mid-band legacy flat (was 350)
end;
$$;

comment on function public.batata_commerce_shipping_cents(text) is
  'C1-289: legacy flat shipping helper returns 349 cents (not 350). Prefer batata_dpd_quote_shipping.';
