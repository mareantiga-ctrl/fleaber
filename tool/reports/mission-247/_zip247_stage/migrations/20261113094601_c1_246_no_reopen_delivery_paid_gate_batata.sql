-- C1 ZIP 246 / C6 C245-F-012 + C245-F-013b
-- F-012: JWT reopen cancelado_reembolsado → reserva_pendente
-- F-013b: set_order_delivery_home on paid order without re-quote

create or replace function public.batata_orders_guard_no_reopen_cancelled()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_old text;
  v_new text;
begin
  if v_uid is null or v_role is distinct from 'authenticated' then
    return NEW;
  end if;
  if TG_OP is distinct from 'UPDATE' then
    return NEW;
  end if;
  v_old := lower(trim(coalesce(OLD.status, '')));
  v_new := lower(trim(coalesce(NEW.status, '')));
  -- ZIP246: include cancelado_reembolsado / reembolsado / devolvida terminals
  if v_old in (
    'cancelado', 'cancelled', 'canceled', 'cancelada',
    'cancelado_reembolsado', 'reembolsado', 'devolvida'
  ) and v_new is distinct from v_old then
    NEW.status := OLD.status;
  end if;
  return NEW;
end;
$fn$;

comment on function public.batata_orders_guard_no_reopen_cancelled() is
  'ZIP246/C6-F-012: JWT authenticated não reabre cancelado/cancelado_reembolsado/devolvida.';

-- Shared paid/terminal gate for delivery setters
create or replace function public.batata_order_delivery_mutation_blocked(p_status text)
returns boolean
language sql
immutable
as $$
  select lower(trim(coalesce(p_status, ''))) in (
    'pago', 'enviado', 'concluido', 'entregue', 'devolvida',
    'cancelado', 'cancelled', 'canceled', 'cancelada',
    'cancelado_reembolsado', 'reembolsado'
  );
$$;

grant execute on function public.batata_order_delivery_mutation_blocked(text)
  to authenticated, service_role;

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
  -- ZIP246 / C6-F-013b: never flip modality after payment without re-quote
  if public.batata_order_delivery_mutation_blocked(v_order.status)
     or coalesce(v_order.amount_paid_cents, 0) > 0
     or nullif(trim(coalesce(v_order.stripe_payment_intent_id, '')), '') is not null
     or nullif(trim(coalesce(v_order.stripe_checkout_session_id, '')), '') is not null
  then
    return jsonb_build_object('ok', false, 'error', 'already_paid');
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
  if public.batata_order_delivery_mutation_blocked(v_order.status)
     or coalesce(v_order.amount_paid_cents, 0) > 0
     or nullif(trim(coalesce(v_order.stripe_payment_intent_id, '')), '') is not null
  then
    return jsonb_build_object('ok', false, 'error', 'already_paid');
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
  if public.batata_order_delivery_mutation_blocked(v_order.status)
     or coalesce(v_order.amount_paid_cents, 0) > 0
     or nullif(trim(coalesce(v_order.stripe_payment_intent_id, '')), '') is not null
  then
    return jsonb_build_object('ok', false, 'error', 'already_paid');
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

revoke all on function public.batata_set_order_delivery_hand(uuid)
  from public, anon;
grant execute on function public.batata_set_order_delivery_hand(uuid)
  to authenticated, service_role;

notify pgrst, 'reload schema';
