-- C1 mission · delivery setters GUC + revoke anon on payout details.
-- Guard blocks delivery_point_* / dpd_service for authenticated without GUC.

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
    shipping_method = coalesce(nullif(trim(shipping_method), ''), 'carrier')
  where id = p_order_id;

  return jsonb_build_object('ok', true, 'dpd_service', 'shop_to_home');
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
    shipping_method = coalesce(nullif(trim(shipping_method), ''), 'carrier')
  where id = p_order_id;

  return jsonb_build_object(
    'ok', true,
    'delivery_point_ref', trim(p_pudo_id),
    'dpd_service', 'shop_to_shop'
  );
end;
$function$;

revoke execute on function public.batata_get_my_payout_details() from anon;
revoke execute on function public.batata_get_my_payout_details() from public;
