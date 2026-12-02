-- Mission 264 / R1.1 — hand seal must never write dpd_service='hand'
-- Canonical (ZIP 242 / 244): hand → shipping_modality='hand', shipping_method='hand',
-- dpd_service=NULL. CHECK orders_dpd_service_chk only allows NULL|shop_to_shop|shop_to_home.
-- 261 reintroduced dpd_service='hand' in seal → CHECK fail on all hand checkouts.
-- Idempotent CREATE OR REPLACE. Rollback: re-apply 261 seal body (NOT recommended).

-- ---------------------------------------------------------------------------
-- A) batata_set_order_delivery_hand — restore NULL dpd_service
-- ---------------------------------------------------------------------------
create or replace function public.batata_set_order_delivery_hand(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_order public.orders%rowtype;
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'auth_required');
  end if;
  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  if v_order.buyer_id is distinct from v_uid
     and not public.batata_is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;
  if v_order.delivery_snapshot_at is not null then
    return jsonb_build_object('ok', false, 'error', 'snapshot_frozen');
  end if;

  perform set_config('batata.allow_internal_order_cols', '1', true);

  update public.orders
  set
    delivery_point_ref = null,
    delivery_point_provider = null,
    delivery_point_label = null,
    dpd_service = null,
    shipping_modality = 'hand',
    shipping_method = 'hand',
    shipping_cents_charged = 0
  where id = p_order_id;

  return jsonb_build_object('ok', true, 'shipping_modality', 'hand', 'dpd_service', null);
end;
$function$;

revoke all on function public.batata_set_order_delivery_hand(uuid)
  from public, anon;
grant execute on function public.batata_set_order_delivery_hand(uuid)
  to authenticated, service_role;

comment on function public.batata_set_order_delivery_hand(uuid) is
  '264/R1.1: hand modality on shipping_modality/method; dpd_service stays NULL (not DPD).';

-- ---------------------------------------------------------------------------
-- B) seal attempt — keep 261 primary-line shipping cents; fix hand → dpd NULL
-- ---------------------------------------------------------------------------
create or replace function public.batata_commerce_seal_attempt_orders_shipping(p_attempt_id uuid)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_att record;
  v_ship int;
  v_total_kg numeric;
  v_band text;
  v_mod text;
  v_lines jsonb := '[]'::jsonb;
  v_agg jsonb;
  v_method text;
  v_provider text;
  v_point text;
  r record;
  v_line jsonb;
  v_line_kg numeric;
  v_line_band text;
  v_primary uuid;
begin
  select * into v_att from public.commerce_checkout_attempts where id = p_attempt_id;
  if not found then
    return;
  end if;

  v_ship := coalesce(v_att.shipping_cents, 0);
  v_method := lower(trim(coalesce(v_att.shipping_method, '')));
  v_provider := lower(trim(coalesce(v_att.delivery_point_provider, '')));
  v_point := nullif(trim(coalesce(v_att.delivery_point_ref, '')), '');

  if public.batata_shipping_method_is_hand(v_method) then
    v_mod := 'hand';
  elsif public.batata_shipping_method_is_pickup(v_method)
        or v_provider in ('dpd_pickup', 'pickup', 'pudo')
        or v_point is not null then
    v_mod := 'shop_to_shop';
    if v_point is null then
      raise exception 'pickup_point_required' using errcode = '22023';
    end if;
  else
    v_mod := 'shop_to_home';
  end if;

  if v_mod = 'hand' then
    perform set_config('batata.allow_internal_order_cols', '1', true);
    update public.orders o
    set shipping_cents_charged = 0,
        shipping_modality = 'hand',
        dpd_service = null,
        shipping_method = case
          when public.batata_shipping_method_is_hand(o.shipping_method) then o.shipping_method
          else 'hand'
        end,
        delivery_point_ref = null,
        delivery_point_provider = null,
        delivery_point_label = null
    where o.checkout_attempt_id = p_attempt_id;
    return;
  end if;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'product_id', o.product_id,
      'quantity', greatest(1, coalesce(o.quantity, 1)),
      'order_id', o.id
    )
  ), '[]'::jsonb)
    into v_lines
  from public.orders o
  where o.checkout_attempt_id = p_attempt_id
    and o.product_id is not null;

  v_agg := public.batata_commerce_aggregate_lines_weight(v_lines);
  if coalesce((v_agg->>'ok')::boolean, false) is not true then
    raise exception '%', coalesce(v_agg->>'message', v_agg->>'error', 'weight_required')
      using errcode = '22023';
  end if;

  v_total_kg := (v_agg->>'total_kg')::numeric;
  v_band := v_agg->>'band';

  select o.id into v_primary
  from public.orders o
  where o.checkout_attempt_id = p_attempt_id
  order by o.created_at nulls last, o.id
  limit 1;

  for r in
    select o.id as order_id, o.product_id, greatest(1, coalesce(o.quantity, 1)) as qty
    from public.orders o
    where o.checkout_attempt_id = p_attempt_id
    order by o.created_at nulls last, o.id
  loop
    v_line := null;
    select e
      into v_line
    from jsonb_array_elements(coalesce(v_agg->'lines', '[]'::jsonb)) e
    where (e->>'product_id')::uuid = r.product_id
    limit 1;

    v_line_kg := coalesce((v_line->>'line_kg')::numeric, null);
    if v_line_kg is null then
      raise exception 'weight_required' using errcode = '22023';
    end if;
    v_line_band := coalesce(v_line->>'band', public.batata_dpd_weight_band(v_line_kg));

    perform set_config('batata.allow_internal_order_cols', '1', true);
    update public.orders o
    set
      shipping_cents_charged = case
        when o.id = v_primary then v_ship
        else 0
      end,
      shipping_weight_kg = v_line_kg,
      shipping_weight_band = v_line_band,
      shipping_weight_charged_kg = v_total_kg,
      shipping_weight_charged_band = v_band,
      shipping_modality = v_mod,
      dpd_service = v_mod,
      shipping_method = case
        when v_mod = 'shop_to_shop' then 'dpd_pickup'
        else coalesce(nullif(trim(o.shipping_method), ''), 'carrier')
      end,
      delivery_point_ref = case
        when v_mod = 'shop_to_shop' then coalesce(o.delivery_point_ref, v_att.delivery_point_ref)
        else null
      end
    where o.id = r.order_id;
  end loop;
end;
$function$;

revoke all on function public.batata_commerce_seal_attempt_orders_shipping(uuid)
  from public, anon, authenticated;
grant execute on function public.batata_commerce_seal_attempt_orders_shipping(uuid)
  to service_role;

comment on function public.batata_commerce_seal_attempt_orders_shipping(uuid) is
  '264/R1.1+261: seal shipping once (primary); hand uses dpd_service=NULL (not DPD).';

-- ---------------------------------------------------------------------------
-- C) Heal any impossible rows if CHECK was ever relaxed (no-op under strict chk)
-- ---------------------------------------------------------------------------
do $$
begin
  perform set_config('batata.allow_internal_order_cols', '1', true);
  update public.orders
  set dpd_service = null
  where dpd_service = 'hand'
     or (
       coalesce(shipping_modality, '') = 'hand'
       and dpd_service is not null
       and dpd_service not in ('shop_to_shop', 'shop_to_home')
     );
exception
  when others then
    raise notice '264 heal hand dpd_service skipped: %', sqlerrm;
end $$;
