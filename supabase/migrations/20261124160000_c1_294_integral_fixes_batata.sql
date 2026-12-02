-- C1-294 — Correção integral pós C3-293/293.1/293.2
-- BATATA: mínimo privilégio; sem Stripe LIVE / DPD comercial; sem tocar live player Mux/LiveKit.

-- =============================================================================
-- F-A3-293-001 / F-C3-2932-001 / F-A3-2931-001 — profiles_directory_public
-- security_invoker=true (268) + RLS own-row → counterpart lookup vazio
-- =============================================================================
alter view public.profiles_directory_public
  set (security_barrier = true, security_invoker = false);

revoke all on public.profiles_directory_public from anon;
grant select on public.profiles_directory_public to authenticated;

-- =============================================================================
-- F-C3-293-001 — revalidate: GRANT authenticated only (nunca anon — C1-270)
-- =============================================================================
do $$
begin
  grant execute on function public.batata_commerce_checkout_revalidate(jsonb, text, uuid, text, jsonb)
    to authenticated, service_role;
exception when undefined_function then
  raise notice 'revalidate 5-arg missing';
end $$;

-- =============================================================================
-- Pickup vs home: dpd_pickup contém 'dpd' e era forçado a home (invalid_line1)
-- =============================================================================
create or replace function public.batata_commerce_validate_delivery(
  p_shipping_method text,
  p_delivery jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_sm text := lower(trim(coalesce(p_shipping_method, '')));
  v_d jsonb := coalesce(p_delivery, '{}'::jsonb);
  v_modality text;
  v_is_hand boolean;
  v_is_pickup boolean;
  v_is_home boolean;
  v_ref text;
  v_prov text;
  v_line1 text;
  v_city text;
  v_postal text;
  v_country text;
  v_phone text;
begin
  if octet_length(v_d::text) > 4096 then
    return jsonb_build_object('ok', false, 'error', 'delivery_too_large');
  end if;

  v_modality := lower(trim(coalesce(v_d->>'shipping_modality', v_d->>'modality', '')));
  v_is_hand := public.batata_shipping_method_is_hand(v_sm)
               or v_modality in ('hand', 'mao', 'mão', 'in_hand');
  v_is_pickup := public.batata_shipping_method_is_pickup(v_sm)
                 or v_modality in ('shop_to_shop', 's2s', 'pickup', 'pudo', 'levantamento')
                 or coalesce(v_d->>'delivery_point_ref', v_d->>'point_ref', '') <> '';

  -- Pickup wins over '%dpd%' home heuristics (dpd_pickup must not demand line1).
  v_is_home := (not v_is_hand) and (not v_is_pickup) and (
    v_modality in ('shop_to_home', 's2h', 'home', 'casa', 'morada')
    or v_sm like '%casa%' or v_sm like '%home%' or v_sm like '%morada%'
    or v_sm like '%transport%' or v_sm like '%carrier%'
    or v_sm like '%ctt%' or v_sm like '%envio%'
    or v_sm in ('dpd', 'carrier', 'shop_to_home', 's2h', 'home')
    or (v_sm like '%dpd%' and v_sm not like '%pickup%' and v_sm not like '%pudo%')
  );

  if not v_is_hand and not v_is_pickup and v_sm <> '' then
    v_is_home := true;
  end if;

  if v_is_hand and not v_is_home and not v_is_pickup then
    return jsonb_build_object('ok', true, 'modality', 'hand');
  end if;

  if v_is_pickup then
    v_ref := trim(coalesce(nullif(v_d->>'delivery_point_ref',''), v_d->>'point_ref', ''));
    v_prov := lower(trim(coalesce(nullif(v_d->>'delivery_point_provider',''), v_d->>'point_provider', 'dpd')));
    if v_ref is null or length(v_ref) < 3 or length(v_ref) > 64 then
      return jsonb_build_object('ok', false, 'error', 'invalid_pickup_ref');
    end if;
    if v_prov not in ('dpd','pickup','pudo','shop_to_shop','s2s','dpd_pickup') then
      return jsonb_build_object('ok', false, 'error', 'invalid_pickup_provider');
    end if;
    if v_ref !~ '^[A-Za-z0-9_.:-]{3,64}$' then
      return jsonb_build_object('ok', false, 'error', 'invalid_pickup_ref');
    end if;
    return jsonb_build_object('ok', true, 'modality', 'pickup');
  end if;

  if v_is_home then
    v_line1 := trim(coalesce(v_d->>'line1', ''));
    v_city := trim(coalesce(v_d->>'city', ''));
    v_postal := trim(coalesce(v_d->>'postal_code', v_d->>'postal', ''));
    v_country := upper(trim(coalesce(v_d->>'country', '')));
    v_phone := trim(coalesce(v_d->>'phone', ''));
    if v_line1 = '' or length(v_line1) > 120 then
      return jsonb_build_object('ok', false, 'error', 'invalid_line1');
    end if;
    if v_city = '' or length(v_city) > 80 then
      return jsonb_build_object('ok', false, 'error', 'invalid_city');
    end if;
    if v_country not in (
      'PT','ES','FR','DE','IT','BE','NL','LU','AT','IE','GB','CH',
      'PL','CZ','SK','HU','RO','BG','HR','SI','GR','SE','DK','FI','NO','EE','LV','LT','MT','CY','IS','LI'
    ) then
      return jsonb_build_object('ok', false, 'error', 'invalid_country');
    end if;
    if v_country = 'PT' and v_postal !~ '^[0-9]{4}-[0-9]{3}$' then
      return jsonb_build_object('ok', false, 'error', 'invalid_postal_code');
    end if;
    if v_country is distinct from 'PT' and (v_postal = '' or length(v_postal) > 16) then
      return jsonb_build_object('ok', false, 'error', 'invalid_postal_code');
    end if;
    if v_phone = '' or length(v_phone) > 20 or v_phone !~ '^\+?[0-9][0-9 \-]{5,18}$' then
      return jsonb_build_object('ok', false, 'error', 'invalid_phone');
    end if;
    return jsonb_build_object('ok', true, 'modality', 'home');
  end if;

  if v_sm = '' then
    return jsonb_build_object('ok', false, 'error', 'missing_shipping_method');
  end if;
  -- Ambiguous aliases (free/gratis/…) — fail closed (F-A4-2932-003)
  return jsonb_build_object('ok', false, 'error', 'invalid_shipping_method');
end;
$$;

revoke all on function public.batata_commerce_validate_delivery(text, jsonb) from public, anon;
grant execute on function public.batata_commerce_validate_delivery(text, jsonb)
  to authenticated, service_role;

-- =============================================================================
-- F-A4-2932-003/004 — shipping cents fail-closed (sem aliases free→349 / gratis→0)
-- =============================================================================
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
  if public.batata_shipping_method_is_hand(v_sm) then
    return 0;
  end if;
  if public.batata_shipping_method_is_pickup(v_sm)
     or v_sm in ('dpd_pickup', 'pickup', 'pudo', 'shop_to_shop', 's2s') then
    -- Prefer batata_dpd_quote_shipping; flat mid-band S2S only as legacy fallback.
    return 299;
  end if;
  if v_sm in (
    'home', 'casa', 'morada', 'shop_to_home', 's2h', 'carrier',
    'transportadora', 'dpd', 'envio'
  ) or v_sm like '%carrier%' or v_sm like '%transport%'
    or v_sm like '%home%' or v_sm like '%casa%' then
    return 449;
  end if;
  raise exception 'invalid_shipping_method' using errcode = 'P0001';
end;
$$;

comment on function public.batata_commerce_shipping_cents(text) is
  'C1-294: fail-closed allowlist. Prefer batata_dpd_quote_shipping for weight bands.';

-- =============================================================================
-- F-A4-2932-006 — product_offers: only counterparty accepts; amount immutable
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
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
begin
  -- service_role / cron may bypass (ops)
  if v_role in ('service_role', 'supabase_admin') and v_uid is null then
    return new;
  end if;

  if tg_op = 'INSERT' then
    select p.seller_id, p.price, coalesce(pr.vacation_mode, false)
      into v_seller, v_price, v_vac
    from public.products p
    left join public.profiles pr on pr.id = p.seller_id
    where p.id = new.product_id;

    if v_seller is null then
      raise exception 'offer_product_missing' using errcode = 'P0001';
    end if;

    new.seller_id := v_seller;
    new.status := 'pending';
    new.responded_at := null;
    if v_uid is not null then
      if new.offered_by is null or new.offered_by not in ('buyer', 'seller') then
        new.offered_by := 'buyer';
      end if;
      if new.offered_by = 'buyer' then
        new.buyer_id := v_uid;
      end if;
    end if;
    if new.list_price is null then
      new.list_price := v_price;
    end if;
    if new.buyer_id is not null and new.buyer_id = new.seller_id then
      raise exception 'offer_buyer_is_seller' using errcode = 'P0001';
    end if;
    if v_vac then
      raise exception 'seller_on_vacation' using errcode = 'P0001';
    end if;
    if new.amount is null or new.amount <= 0
       or new.amount > coalesce(v_price, new.list_price, new.amount) then
      raise exception 'invalid_offer_amount' using errcode = 'P0001';
    end if;
    if new.amount > 100000 then
      raise exception 'invalid_offer_amount' using errcode = 'P0001';
    end if;
    return new;
  end if;

  if tg_op = 'UPDATE' then
    if new.product_id is distinct from old.product_id
       or new.buyer_id is distinct from old.buyer_id
       or new.seller_id is distinct from old.seller_id
       or new.offered_by is distinct from old.offered_by then
      raise exception 'offer_fields_immutable' using errcode = '42501';
    end if;
    if new.amount is distinct from old.amount then
      raise exception 'offer_amount_immutable' using errcode = '42501';
    end if;
    if lower(coalesce(old.status, '')) in ('accepted', 'rejected', 'expired', 'cancelled', 'superseded') then
      if new.status is distinct from old.status
         or new.responded_at is distinct from old.responded_at
         or new.amount is distinct from old.amount then
        raise exception 'offer_terminal_frozen' using errcode = '42501';
      end if;
      return new;
    end if;
    if lower(coalesce(new.status, '')) = 'accepted'
       and lower(coalesce(old.status, '')) is distinct from 'accepted' then
      -- Counterparty only: buyer-offer → seller accepts; seller-offer → buyer accepts
      if coalesce(old.offered_by, 'buyer') = 'buyer' then
        if v_uid is null or v_uid is distinct from old.seller_id then
          raise exception 'offer_accept_not_authorized' using errcode = '42501';
        end if;
      else
        if v_uid is null or v_uid is distinct from old.buyer_id then
          raise exception 'offer_accept_not_authorized' using errcode = '42501';
        end if;
      end if;
      new.responded_at := coalesce(new.responded_at, timezone('utc', now()));
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_batata_product_offers_guard_authority on public.product_offers;
drop trigger if exists batata_product_offers_guard_authority on public.product_offers;
create trigger trg_batata_product_offers_guard_authority
  before insert or update on public.product_offers
  for each row execute function public.batata_product_offers_guard_authority();

-- =============================================================================
-- F-A4-2932-002 — draft cannot stay listed on marketplace
-- =============================================================================
create or replace function public.batata_products_draft_not_listed()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if coalesce(new.is_draft, false) then
    new.list_on_marketplace := false;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_batata_products_draft_not_listed on public.products;
create trigger trg_batata_products_draft_not_listed
  before insert or update of is_draft, list_on_marketplace on public.products
  for each row execute function public.batata_products_draft_not_listed();

-- Residuais draft∧listed: Hub já filtra is_draft=false. Trigger cobre writes futuros.
-- Backfill directo bloqueado por batata_products_owner_guard em drafts com preço inválido.

-- =============================================================================
-- F-A4-2932-005 — Hub live public msgs: username only (owner decision)
-- =============================================================================
create or replace view public.hub_live_messages_public
with (security_barrier = true, security_invoker = true)
as
select
  m.id,
  m.live_id,
  m.kind,
  case
    when m.kind = 'system' then
      regexp_replace(
        regexp_replace(
          m.body,
          '^(🛍️ |↩ )(.+?)( (pediu|reservou|cancelou|adicionou|comprou)\M)',
          E'\\1Um comprador\\3',
          'g'
        ),
        ' · [^·]+ tem 5 dias para pagar$',
        ' · Um comprador tem 5 dias para pagar'
      )
    else m.body
  end as body,
  case
    when m.kind in ('chat', 'tip') then
      case
        when m.user_id is not null and m.user_id = hl.seller_id then
          coalesce(nullif(trim(hl.seller_handle), ''), 'Vendedor')
        else
          coalesce(nullif(trim(hp.handle), ''), 'Um comprador')
      end
    else 'Sistema'
  end as sender_label,
  m.tip_amount,
  m.created_at,
  coalesce(m.channel, 'fleaber') as channel
from public.live_messages m
join public.hub_lives_public hl on hl.id = m.live_id
left join public.hub_profiles_public hp on hp.id = m.user_id
where m.kind in ('chat', 'tip', 'system')
  and lower(trim(coalesce(m.channel, 'fleaber'))) in ('fleaber', 'hub');

comment on view public.hub_live_messages_public is
  'C1-294: chat público Hub — username/handle only (owner); sem full_name.';

grant select on public.hub_live_messages_public to anon, authenticated;

notify pgrst, 'reload schema';
