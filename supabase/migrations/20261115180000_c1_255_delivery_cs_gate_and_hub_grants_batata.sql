-- C1 Mission 255 — delivery CS lock + hub view grants + reconcile observability
-- D16-F001: hand/pickup must block when stripe_checkout_session_id is set (same as home).
-- D15-F003: revoke DML on public hub catalogue views (SELECT only).
-- D16-F002: surface Edge non-2xx into invoke result (cron false-green).

-- ─── 1) Delivery modality gates (align hand/pickup with home) ───────────────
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
     or nullif(trim(coalesce(v_order.stripe_checkout_session_id, '')), '') is not null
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
     or nullif(trim(coalesce(v_order.stripe_checkout_session_id, '')), '') is not null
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

revoke all on function public.batata_set_order_delivery_hand(uuid) from public, anon;
grant execute on function public.batata_set_order_delivery_hand(uuid) to authenticated, service_role;
revoke all on function public.batata_set_order_delivery_pickup(uuid, text, text, text, text, text, text) from public, anon;
grant execute on function public.batata_set_order_delivery_pickup(uuid, text, text, text, text, text, text) to authenticated, service_role;

-- ─── 2) Hub public views: SELECT only ───────────────────────────────────────
do $$
declare
  v text;
begin
  foreach v in array array[
    'hub_profiles_public',
    'hub_products_public',
    'hub_lives_public',
    'hub_lives_discovery_public',
    'hub_live_items_public'
  ]
  loop
    if to_regclass('public.' || v) is not null then
      execute format('revoke insert, update, delete, truncate on public.%I from anon, authenticated, public', v);
      execute format('grant select on public.%I to anon, authenticated', v);
    end if;
  end loop;
end $$;

-- ─── 3) Ops probe: overdue expire queue / stalled claims ─────────────────────
create or replace function public.batata_ops_expire_queue_health()
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_due_zero int := 0;
  v_open int := 0;
  v_oldest timestamptz;
begin
  select count(*)::int into v_open
  from public.commerce_checkout_expire_queue
  where processed_at is null;

  select count(*)::int, min(next_retry_at) into v_due_zero, v_oldest
  from public.commerce_checkout_expire_queue
  where processed_at is null
    and next_retry_at < now()
    and coalesce(attempt_count, 0) = 0;

  return jsonb_build_object(
    'ok', v_due_zero = 0,
    'open', v_open,
    'due_attempt_count_zero', v_due_zero,
    'oldest_due_next_retry_at', v_oldest,
    'alert', case when v_due_zero > 0 then 'expire_queue_stalled_attempt_count_zero' else null end
  );
end;
$function$;

revoke all on function public.batata_ops_expire_queue_health() from public, anon, authenticated;
grant execute on function public.batata_ops_expire_queue_health() to service_role;

notify pgrst, 'reload schema';
