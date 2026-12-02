-- C1-292 — Structural delivery + quantity guards (C3-290/291)
-- F-A1-290-001 / F-A1-291-001 / F-A1-288-001
-- F-A1-290-002 / F-A1-291-002 / F-A1-288-011
-- BATATA: password policy untouched; Stripe TEST / DPD create OFF; no LIVE.

-- ---------------------------------------------------------------------------
-- Strict line quantity parser (number JSON only, int >= 1)
-- ---------------------------------------------------------------------------
create or replace function public.batata_commerce_parse_line_qty(p_line jsonb)
returns int
language plpgsql
immutable
as $$
declare
  v_raw jsonb;
  v_num numeric;
  v_qty int;
begin
  if p_line is null or jsonb_typeof(p_line) is distinct from 'object' then
    raise exception 'invalid_quantity';
  end if;
  if not (p_line ? 'quantity') then
    raise exception 'invalid_quantity';
  end if;
  v_raw := p_line->'quantity';
  if v_raw is null or jsonb_typeof(v_raw) = 'null' then
    raise exception 'invalid_quantity';
  end if;
  -- Reject strings / bools / arrays / objects (F-A1-291-002)
  if jsonb_typeof(v_raw) is distinct from 'number' then
    raise exception 'invalid_quantity';
  end if;
  v_num := (v_raw #>> '{}')::numeric;
  if v_num is null or v_num <> trunc(v_num) then
    raise exception 'invalid_quantity';
  end if;
  v_qty := v_num::int;
  if v_qty is null or v_qty < 1 then
    raise exception 'invalid_quantity';
  end if;
  if v_qty > 999 then
    raise exception 'invalid_quantity';
  end if;
  return v_qty;
end;
$$;

revoke all on function public.batata_commerce_parse_line_qty(jsonb) from public, anon;
grant execute on function public.batata_commerce_parse_line_qty(jsonb)
  to authenticated, service_role, supabase_auth_admin;

create or replace function public.batata_commerce_normalize_qty(p_qty int)
returns int
language plpgsql
immutable
as $$
begin
  if p_qty is null or p_qty < 1 or p_qty > 999 then
    raise exception 'invalid_quantity';
  end if;
  return p_qty;
end;
$$;

-- ---------------------------------------------------------------------------
-- Delivery validation — classify by shipping helpers, not fragile LIKE on line1
-- ---------------------------------------------------------------------------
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
  v_d jsonb;
  v_sm text := lower(trim(coalesce(p_shipping_method, '')));
  v_modality text;
  v_postal text;
  v_country text;
  v_line1 text;
  v_city text;
  v_phone text;
  v_ref text;
  v_prov text;
  v_is_hand boolean;
  v_is_pickup boolean;
  v_is_home boolean;
begin
  -- Type guard (F-A1-291-001)
  if p_delivery is null then
    v_d := '{}'::jsonb;
  elsif jsonb_typeof(p_delivery) is distinct from 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_delivery_type');
  else
    v_d := p_delivery;
  end if;

  if octet_length(v_d::text) > 4096 then
    return jsonb_build_object('ok', false, 'error', 'delivery_too_large');
  end if;

  v_modality := lower(trim(coalesce(v_d->>'shipping_modality', v_d->>'modality', '')));
  v_is_hand := public.batata_shipping_method_is_hand(v_sm)
               or v_modality in ('hand', 'mao', 'mão', 'in_hand');
  v_is_pickup := public.batata_shipping_method_is_pickup(v_sm)
                 or v_modality in ('shop_to_shop', 's2s', 'pickup', 'pudo', 'levantamento')
                 or coalesce(v_d->>'delivery_point_ref', v_d->>'point_ref', '') <> '';
  -- Everything else that is a real shipping method is home/carrier
  v_is_home := (not v_is_hand) and (
    v_is_pickup is false
    or v_modality in ('shop_to_home', 's2h', 'home', 'casa', 'morada')
    or v_sm like '%casa%' or v_sm like '%home%' or v_sm like '%morada%'
    or v_sm like '%transport%' or v_sm like '%carrier%' or v_sm like '%dpd%'
    or v_sm like '%ctt%' or v_sm like '%envio%' or v_sm in ('dpd', 'carrier', 'shop_to_home', 's2h')
  );

  -- Ambiguous: method present but neither hand nor pickup → treat as home
  if not v_is_hand and not v_is_pickup and v_sm <> '' then
    v_is_home := true;
  end if;

  if v_is_hand and not v_is_home and not v_is_pickup then
    return jsonb_build_object('ok', true, 'modality', 'hand');
  end if;

  if v_is_pickup and not v_is_home then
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
    -- Real ISO allowlist (reject XX/ZZ etc.) — Fleaber PT-first + EU/EEA common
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

  -- No method / empty: fail closed unless explicitly hand
  if v_sm = '' then
    return jsonb_build_object('ok', false, 'error', 'missing_shipping_method');
  end if;
  return jsonb_build_object('ok', false, 'error', 'invalid_delivery');
end;
$$;

revoke all on function public.batata_commerce_validate_delivery(text, jsonb) from public, anon;
grant execute on function public.batata_commerce_validate_delivery(text, jsonb)
  to authenticated, service_role;

-- Trigger: never skip non-hand (empty columns used to bypass)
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
  if public.batata_shipping_method_is_hand(new.shipping_method) then
    return new;
  end if;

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

  v_check := public.batata_commerce_validate_delivery(new.shipping_method, v_delivery);
  if coalesce((v_check->>'ok')::boolean, false) is not true then
    raise exception '%', coalesce(v_check->>'error', 'invalid_delivery');
  end if;
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Revalidate: no silent qty coercion
-- ---------------------------------------------------------------------------
create or replace function public.batata_commerce_checkout_revalidate(
  p_lines jsonb,
  p_shipping_method text,
  p_seller_id uuid default null,
  p_guest_token text default null,
  p_delivery jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path to public, extensions
as $function$
declare
  v_actor jsonb;
  v_buyer uuid;
  v_guest uuid;
  v_mode text;
  v_line jsonb;
  v_avail jsonb := '[]'::jsonb;
  v_unavail jsonb := '[]'::jsonb;
  v_items_cents int := 0;
  v_ship_cents int;
  v_prot_cents int;
  v_total_cents int;
  v_seller uuid := p_seller_id;
  v_product_id uuid;
  v_live_item_id uuid;
  v_req_id uuid;
  v_avail_req uuid;
  v_qty int;
  v_unit_cents int;
  v_line_cents int;
  v_check jsonb;
  v_price numeric;
  v_bag_changed boolean := false;
  v_idx int := 0;
  v_pseller uuid;
  v_del_check jsonb;
begin
  v_actor := public.batata_commerce_resolve_checkout_actor(p_guest_token);
  if coalesce((v_actor->>'ok')::boolean, false) is not true then
    return v_actor;
  end if;
  v_mode := v_actor->>'mode';
  v_buyer := nullif(v_actor->>'buyer_id', '')::uuid;
  v_guest := nullif(v_actor->>'guest_session_id', '')::uuid;
  if p_lines is null or jsonb_typeof(p_lines) is distinct from 'array' or jsonb_array_length(p_lines) < 1 then
    return jsonb_build_object('ok', false, 'error', 'empty_lines');
  end if;

  -- Delivery precheck for non-hand (same family as begin)
  if not public.batata_shipping_method_is_hand(p_shipping_method) then
    v_del_check := public.batata_commerce_validate_delivery(
      p_shipping_method, coalesce(p_delivery, '{}'::jsonb)
    );
    if coalesce((v_del_check->>'ok')::boolean, false) is not true then
      return jsonb_build_object(
        'ok', false,
        'error', coalesce(v_del_check->>'error', 'invalid_delivery'),
        'delivery', v_del_check
      );
    end if;
  end if;

  begin
    v_ship_cents := public.batata_commerce_quote_shipping_cents(
      p_shipping_method, p_lines, coalesce(p_delivery, '{}'::jsonb)
    );
  exception when others then
    return jsonb_build_object(
      'ok', false,
      'error', case
        when SQLERRM ilike '%pickup_point%' then 'pickup_point_required'
        when SQLERRM ilike '%weight_required%' then 'weight_required'
        when SQLERRM ilike '%modality_method_mismatch%' then 'modality_method_mismatch'
        when SQLERRM ilike '%missing_modality%' then 'missing_modality'
        when SQLERRM ilike '%invalid_shipping_method%' then 'invalid_shipping_method'
        else 'shipping_quote_failed'
      end,
      'message', left(SQLERRM, 180)
    );
  end;

  for v_line in select * from jsonb_array_elements(p_lines)
  loop
    v_idx := v_idx + 1;
    begin
      v_qty := public.batata_commerce_parse_line_qty(v_line);
    exception when others then
      return jsonb_build_object('ok', false, 'error', 'invalid_quantity', 'index', v_idx - 1);
    end;
    v_product_id := nullif(trim(coalesce(v_line->>'product_id', '')), '')::uuid;
    v_live_item_id := nullif(trim(coalesce(v_line->>'live_item_id', '')), '')::uuid;
    v_req_id := nullif(trim(coalesce(v_line->>'reservation_request_id', '')), '')::uuid;
    if v_req_id is not null then
      if not public.batata_commerce_reservation_usable_by_actor(
           v_req_id, v_buyer, v_guest
         ) then
        return jsonb_build_object(
          'ok', false,
          'error', 'reservation_not_authorized',
          'reservation_request_id', v_req_id,
          'message', 'reservation_id_alone_does_not_authorize_checkout'
        );
      end if;
    end if;
    if v_product_id is null and v_live_item_id is not null then
      select coalesce(product_id, checkout_product_id) into v_product_id
      from public.live_items where id = v_live_item_id;
    end if;
    if v_product_id is null then
      v_bag_changed := true;
      v_unavail := v_unavail || jsonb_build_array(jsonb_build_object(
        'index', v_idx - 1, 'reason', 'missing_product',
        'reservation_request_id', v_req_id
      ));
      continue;
    end if;
    select seller_id into v_pseller from public.products where id = v_product_id;
    if v_seller is null then
      v_seller := v_pseller;
    elsif v_pseller is distinct from v_seller then
      return jsonb_build_object('ok', false, 'error', 'multi_seller_bag');
    end if;
    select price into v_price from public.products where id = v_product_id;
    if (v_price is null or v_price <= 0) and v_live_item_id is not null then
      select price into v_price from public.live_items where id = v_live_item_id;
    end if;
    if v_price is null or v_price <= 0 then
      v_bag_changed := true;
      v_unavail := v_unavail || jsonb_build_array(jsonb_build_object(
        'index', v_idx - 1, 'product_id', v_product_id, 'reason', 'missing_price'
      ));
      continue;
    end if;
    v_unit_cents := round(v_price * 100)::int;
    v_line_cents := v_unit_cents * v_qty;
    v_avail_req := case when v_mode = 'guest' then null else v_req_id end;
    v_check := public.batata_commerce_line_availability(
      v_product_id, v_qty, v_buyer, v_avail_req, null
    );
    if coalesce((v_check->>'available')::boolean, false) then
      v_items_cents := v_items_cents + v_line_cents;
      v_avail := v_avail || jsonb_build_array(jsonb_build_object(
        'index', v_idx - 1,
        'product_id', v_product_id,
        'live_item_id', v_live_item_id,
        'reservation_request_id', v_req_id,
        'quantity', v_qty,
        'unit_cents', v_unit_cents,
        'line_cents', v_line_cents,
        'guaranteed', coalesce((v_check->>'guaranteed')::boolean, false) and v_mode = 'authenticated'
      ));
    else
      v_bag_changed := true;
      v_unavail := v_unavail || jsonb_build_array(jsonb_build_object(
        'index', v_idx - 1,
        'product_id', v_product_id,
        'live_item_id', v_live_item_id,
        'reservation_request_id', v_req_id,
        'quantity', v_qty,
        'reason', coalesce(v_check->>'reason', 'unavailable')
      ));
    end if;
  end loop;

  if jsonb_array_length(v_avail) = 0 then
    return jsonb_build_object(
      'ok', true,
      'bag_changed', true,
      'all_unavailable', true,
      'mode', v_mode,
      'available_lines', v_avail,
      'unavailable_lines', v_unavail,
      'seller_id', v_seller,
      'quote', jsonb_build_object(
        'items_cents', 0, 'shipping_cents', 0,
        'protection_fee_cents', 0, 'total_cents', 0
      )
    );
  end if;
  v_prot_cents := public.batata_commerce_protection_fee_cents(v_items_cents, v_ship_cents);
  v_total_cents := v_items_cents + v_ship_cents + v_prot_cents;
  return jsonb_build_object(
    'ok', true,
    'bag_changed', v_bag_changed,
    'all_unavailable', false,
    'mode', v_mode,
    'available_lines', v_avail,
    'unavailable_lines', v_unavail,
    'seller_id', v_seller,
    'shipping_method', p_shipping_method,
    'quote', jsonb_build_object(
      'items_cents', v_items_cents,
      'shipping_cents', v_ship_cents,
      'protection_fee_cents', v_prot_cents,
      'total_cents', v_total_cents
    )
  );
end;
$function$;

comment on function public.batata_commerce_validate_delivery(text, jsonb) is
  'C1-292: home/pickup/hand classifiers + ISO country allowlist; rejects empty/incomplete.';
comment on function public.batata_commerce_parse_line_qty(jsonb) is
  'C1-292: quantity must be JSON number int >= 1 (no string/null/0 coercion).';
comment on function public.batata_commerce_checkout_revalidate(jsonb, text, uuid, text, jsonb) is
  'C1-292: strict qty + delivery validate for non-hand before quote.';
