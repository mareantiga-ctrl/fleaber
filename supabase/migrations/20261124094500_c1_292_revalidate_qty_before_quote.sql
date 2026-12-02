-- C1-292 follow-up: qty before quote; inject modality from validate into delivery for quote.
-- Prevents missing_modality masking invalid_quantity; home without explicit modality still quotes.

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
  v_delivery jsonb := coalesce(p_delivery, '{}'::jsonb);
  v_modality text;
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

  -- Strict qty pre-pass BEFORE quote (F-A1-290-002 / F-A1-291-002)
  v_idx := 0;
  for v_line in select * from jsonb_array_elements(p_lines)
  loop
    v_idx := v_idx + 1;
    begin
      perform public.batata_commerce_parse_line_qty(v_line);
    exception when others then
      return jsonb_build_object('ok', false, 'error', 'invalid_quantity', 'index', v_idx - 1);
    end;
  end loop;

  -- Delivery precheck for non-hand; inject server modality for quote
  if not public.batata_shipping_method_is_hand(p_shipping_method) then
    v_del_check := public.batata_commerce_validate_delivery(
      p_shipping_method, v_delivery
    );
    if coalesce((v_del_check->>'ok')::boolean, false) is not true then
      return jsonb_build_object(
        'ok', false,
        'error', coalesce(v_del_check->>'error', 'invalid_delivery'),
        'delivery', v_del_check
      );
    end if;
    v_modality := nullif(trim(coalesce(v_del_check->>'modality', '')), '');
    if v_modality = 'home' then
      v_modality := 'shop_to_home';
    elsif v_modality = 'pickup' then
      v_modality := 'shop_to_shop';
    elsif v_modality = 'hand' then
      v_modality := 'hand';
    end if;
    if v_modality is not null
       and nullif(trim(coalesce(v_delivery->>'shipping_modality', '')), '') is null then
      v_delivery := v_delivery || jsonb_build_object('shipping_modality', v_modality);
    end if;
    if v_modality = 'shop_to_home'
       and nullif(trim(coalesce(v_delivery->>'delivery_point_provider',
                                v_delivery->>'point_provider', '')), '') is null then
      v_delivery := v_delivery || jsonb_build_object(
        'delivery_point_provider', 'home',
        'point_provider', 'home'
      );
    end if;
  end if;

  begin
    v_ship_cents := public.batata_commerce_quote_shipping_cents(
      p_shipping_method, p_lines, v_delivery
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

  v_idx := 0;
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

comment on function public.batata_commerce_checkout_revalidate(jsonb, text, uuid, text, jsonb) is
  'C1-292: strict qty pre-pass + delivery validate + modality inject before quote.';
