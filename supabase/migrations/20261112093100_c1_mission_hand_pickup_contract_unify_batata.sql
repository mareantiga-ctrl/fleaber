-- C1 Block C: unify hand ≠ pickup ≠ home
-- - is_hand must NOT treat levantamento/pickup as mão (align CPI)
-- - seal must not convert pickup-without-PUDO into shop_to_home
-- - setters write shipping_modality + canonical method

begin;

create or replace function public.batata_shipping_method_is_hand(p_method text)
returns boolean
language sql
immutable
as $$
  select lower(trim(coalesce(p_method, ''))) in (
    'hand', 'mao', 'mão',
    'entrega_mao', 'entrega_mão',
    'entrega em mao', 'entrega em mão',
    'entrega em mão (€0.00)', 'entrega em mao (€0.00)',
    'entrega em mão (0,00 €)', 'entrega em mao (0,00 €)'
  );
$$;

create or replace function public.batata_shipping_method_is_pickup(p_method text)
returns boolean
language sql
immutable
as $$
  select
    lower(trim(coalesce(p_method, ''))) in (
      'pickup', 'levantamento', 'dpd_pickup', 'shop_to_shop', 's2s', 'pudo',
      'recolha', 'ponto de recolha', 'ponto_recolha'
    )
    or lower(trim(coalesce(p_method, ''))) like '%pickup%'
    or lower(trim(coalesce(p_method, ''))) like '%levantamento%'
    or lower(trim(coalesce(p_method, ''))) like '%shop_to_shop%';
$$;

grant execute on function public.batata_shipping_method_is_hand(text)
  to anon, authenticated, service_role;
grant execute on function public.batata_shipping_method_is_pickup(text)
  to anon, authenticated, service_role;

-- Hand setter (symmetry with home/pickup)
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
    dpd_service = 'hand',
    shipping_modality = 'hand',
    shipping_method = 'hand',
    shipping_cents_charged = 0
  where id = p_order_id;

  return jsonb_build_object('ok', true, 'shipping_modality', 'hand');
end;
$function$;

revoke all on function public.batata_set_order_delivery_hand(uuid)
  from public, anon;
grant execute on function public.batata_set_order_delivery_hand(uuid)
  to authenticated, service_role;

-- Home/pickup setters: also stamp shipping_modality
create or replace function public.batata_set_order_delivery_home(p_order_id uuid)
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
    delivery_point_provider = 'home',
    delivery_point_label = null,
    dpd_service = 'shop_to_home',
    shipping_modality = 'shop_to_home',
    shipping_method = case
      when public.batata_shipping_method_is_hand(shipping_method)
        or public.batata_shipping_method_is_pickup(shipping_method)
      then 'carrier'
      else coalesce(nullif(trim(shipping_method), ''), 'carrier')
    end
  where id = p_order_id;

  return jsonb_build_object('ok', true, 'dpd_service', 'shop_to_home', 'shipping_modality', 'shop_to_home');
end;
$function$;

create or replace function public.batata_set_order_delivery_pickup(
  p_order_id uuid,
  p_pudo_id text,
  p_label text,
  p_address1 text default null,
  p_zip text default null,
  p_city text default null,
  p_country text default 'PT'
)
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
  if p_order_id is null or nullif(trim(p_pudo_id), '') is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_args');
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
  if lower(coalesce(v_order.status, '')) in (
    'enviado', 'concluido', 'entregue', 'cancelado', 'cancelled', 'devolvida'
  ) then
    return jsonb_build_object('ok', false, 'error', 'status_blocked');
  end if;

  perform set_config('batata.allow_internal_order_cols', '1', true);

  update public.orders
  set
    delivery_point_ref = trim(p_pudo_id),
    delivery_point_provider = 'dpd_pickup',
    delivery_point_label = coalesce(nullif(trim(p_label), ''), trim(p_pudo_id)),
    delivery_line1 = coalesce(nullif(trim(p_address1), ''), delivery_line1),
    delivery_postal_code = coalesce(nullif(trim(p_zip), ''), delivery_postal_code),
    delivery_city = coalesce(nullif(trim(p_city), ''), delivery_city),
    delivery_country = coalesce(nullif(trim(p_country), ''), delivery_country, 'PT'),
    dpd_service = 'shop_to_shop',
    shipping_modality = 'shop_to_shop',
    shipping_method = 'dpd_pickup'
  where id = p_order_id;

  return jsonb_build_object(
    'ok', true,
    'delivery_point_ref', trim(p_pudo_id),
    'dpd_service', 'shop_to_shop',
    'shipping_modality', 'shop_to_shop'
  );
end;
$function$;

-- Seal: explicit hand / pickup / home — never silent pickup→home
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
        dpd_service = 'hand',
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

  for r in
    select o.id as order_id, o.product_id, greatest(1, coalesce(o.quantity, 1)) as qty
    from public.orders o
    where o.checkout_attempt_id = p_attempt_id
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
      shipping_cents_charged = v_ship,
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

commit;
