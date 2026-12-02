-- A2-308.1 / C1 integrate — F-A2-3081-002/004/005/006
-- Hardens batata_bundle_pay_now_begin + batata_fulfill_accepted_price_offer.
-- NO GRANT INSERT on orders. Soft-hold (lrr pending) untouched.

CREATE OR REPLACE FUNCTION public.batata_bundle_pay_now_begin(
  p_bundle_id uuid,
  p_shipping_method text,
  p_delivery jsonb DEFAULT '{}'::jsonb,
  p_client_idempotency_key text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_b public.product_bundles%rowtype;
  v_lines jsonb := '[]'::jsonb;
  v_pid uuid;
  v_qty int;
  v_begin jsonb;
  v_attempt_id uuid;
  v_ship text := nullif(trim(coalesce(p_shipping_method, '')), '');
  v_active_attempt uuid;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'auth_required');
  end if;
  if p_bundle_id is null then
    return jsonb_build_object('ok', false, 'error', 'missing_bundle');
  end if;
  if v_ship is null then
    return jsonb_build_object('ok', false, 'error', 'missing_shipping_method');
  end if;

  select * into v_b from public.product_bundles where id = p_bundle_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  if v_b.buyer_id is distinct from v_uid then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;

  -- F-A2-3081-002: never create new orders after a paid purchase.
  if exists (
    select 1 from public.orders o
    where o.bundle_id = p_bundle_id
      and lower(coalesce(o.status, '')) in (
        'pago', 'paid', 'enviado', 'entregue', 'concluido', 'recebido', 'completed'
      )
  ) then
    return jsonb_build_object('ok', false, 'error', 'bundle_already_paid');
  end if;

  -- Reuse active payment_processing attempt (double-tap / reopen sheet).
  select a.id into v_active_attempt
  from public.commerce_checkout_attempts a
  join public.orders o on o.checkout_attempt_id = a.id and o.bundle_id = p_bundle_id
  where lower(coalesce(a.status, '')) = 'payment_processing'
    and a.expires_at > timezone('utc', now())
    and a.buyer_id = v_uid
  order by a.created_at desc
  limit 1;
  if v_active_attempt is not null then
    return jsonb_build_object(
      'ok', true,
      'reused_attempt', true,
      'bundle_id', p_bundle_id,
      'checkout_attempt_id', v_active_attempt,
      'order_ids', (
        select coalesce(jsonb_agg(o.id), '[]'::jsonb)
        from public.orders o where o.checkout_attempt_id = v_active_attempt
      ),
      'items_cents', (select items_cents from public.commerce_checkout_attempts where id = v_active_attempt),
      'total_cents', (select total_cents from public.commerce_checkout_attempts where id = v_active_attempt),
      'shipping_cents', (select shipping_cents from public.commerce_checkout_attempts where id = v_active_attempt),
      'protection_fee_cents', (select protection_fee_cents from public.commerce_checkout_attempts where id = v_active_attempt)
    );
  end if;

  if lower(trim(coalesce(v_b.status, ''))) not in ('pending', 'purchased') then
    return jsonb_build_object(
      'ok', false,
      'error', 'invalid_bundle_status',
      'status', v_b.status
    );
  end if;
  if v_b.product_ids is null or cardinality(v_b.product_ids) < 1 then
    return jsonb_build_object('ok', false, 'error', 'empty_bundle');
  end if;

  for v_pid, v_qty in
    select x.pid, count(*)::int from unnest(v_b.product_ids) x(pid) group by x.pid
  loop
    v_lines := v_lines || jsonb_build_array(jsonb_build_object(
      'product_id', v_pid, 'quantity', v_qty
    ));
  end loop;

  perform set_config('batata.allow_internal_order_cols', '1', true);

  v_begin := public.batata_commerce_checkout_begin(
    v_lines,
    v_ship,
    'stripe',
    coalesce(p_delivery, '{}'::jsonb),
    null,
    coalesce(
      nullif(trim(coalesce(p_client_idempotency_key, '')), ''),
      'bundle_now:' || p_bundle_id::text
    ),
    false,
    null
  );
  if coalesce((v_begin->>'ok')::boolean, false) is not true then
    return v_begin;
  end if;

  v_attempt_id := nullif(v_begin->>'checkout_attempt_id', '')::uuid;

  if v_attempt_id is not null then
    update public.orders o
      set bundle_id = p_bundle_id
    where o.checkout_attempt_id = v_attempt_id
      and (o.bundle_id is distinct from p_bundle_id);

    update public.product_bundles set
      status = 'purchased',
      checkout_attempt_id = v_attempt_id
    where id = p_bundle_id;
  end if;

  return jsonb_build_object(
    'ok', true,
    'bundle_id', p_bundle_id,
    'checkout_attempt_id', v_attempt_id,
    'items_cents', v_begin->'items_cents',
    'shipping_cents', v_begin->'shipping_cents',
    'protection_fee_cents', v_begin->'protection_fee_cents',
    'total_cents', v_begin->'total_cents',
    'order_ids', v_begin->'order_ids',
    'begin', v_begin
  );
end;
$function$;

REVOKE ALL ON FUNCTION public.batata_bundle_pay_now_begin(uuid, text, jsonb, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.batata_bundle_pay_now_begin(uuid, text, jsonb, text)
  TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.batata_fulfill_accepted_price_offer(p_offer_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_offer public.product_offers%rowtype;
  v_product public.products%rowtype;
  v_order public.orders%rowtype;
  v_existing_id uuid;
  v_expires timestamptz := timezone('utc', now()) + interval '5 days';
  v_avail jsonb;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'auth_required');
  end if;
  if p_offer_id is null then
    return jsonb_build_object('ok', false, 'error', 'missing_offer');
  end if;

  select * into v_offer from public.product_offers where id = p_offer_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  if v_uid is distinct from v_offer.buyer_id
     and v_uid is distinct from v_offer.seller_id then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;
  if lower(trim(coalesce(v_offer.status, ''))) is distinct from 'accepted' then
    return jsonb_build_object(
      'ok', false,
      'error', 'offer_not_accepted',
      'status', v_offer.status
    );
  end if;
  -- F-A2-3081-005: expired accepted offer must not create list-price order.
  if v_offer.expires_at is not null
     and v_offer.expires_at <= timezone('utc', now()) then
    return jsonb_build_object('ok', false, 'error', 'offer_expired');
  end if;
  if v_offer.product_id is null or v_offer.buyer_id is null or v_offer.seller_id is null then
    return jsonb_build_object('ok', false, 'error', 'offer_incomplete');
  end if;
  if coalesce(v_offer.amount, 0) <= 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_amount');
  end if;

  select * into v_product from public.products where id = v_offer.product_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'product_unavailable');
  end if;
  if coalesce(v_product.is_sold, false) then
    return jsonb_build_object('ok', false, 'error', 'product_sold');
  end if;

  -- F-A2-3081-004/006: capacity (soft-hold) instead of blanket other_active_order
  -- that blocked reserva_pendente peers / old pago on multi-qty products.
  v_avail := public.batata_product_checkout_available(v_offer.product_id, null, 1);
  if coalesce((v_avail->>'ok')::boolean, false) is not true then
    return jsonb_build_object(
      'ok', false,
      'error', 'stock_unavailable',
      'detail', v_avail
    );
  end if;

  select o.id into v_existing_id
  from public.orders o
  where o.product_id = v_offer.product_id
    and o.buyer_id = v_offer.buyer_id
    and lower(trim(coalesce(o.status, ''))) in ('reserva_pendente', 'reservado')
  order by o.created_at desc nulls last
  limit 1;

  perform set_config('batata.allow_internal_order_cols', '1', true);

  begin
    if v_existing_id is not null then
      update public.orders
      set price_total = v_offer.amount,
          status = 'reservado',
          reservation_expires_at = v_expires,
          is_reservation = true,
          payment_method = 'Proposta de preço aceite',
          product_offer_id = v_offer.id
      where id = v_existing_id
      returning * into v_order;
    else
      insert into public.orders (
        product_id, buyer_id, seller_id, price_total, status,
        reservation_expires_at, is_reservation, payment_method, product_offer_id
      ) values (
        v_offer.product_id, v_offer.buyer_id, v_offer.seller_id, v_offer.amount,
        'reservado', v_expires, true, 'Proposta de preço aceite', v_offer.id
      )
      returning * into v_order;
    end if;
  exception
    when sqlstate '23514' then
      return jsonb_build_object(
        'ok', false,
        'error', 'stock_unavailable',
        'detail', SQLERRM
      );
  end;

  update public.product_offers po
  set status = 'superseded',
      responded_at = timezone('utc', now())
  where po.product_id = v_offer.product_id
    and po.id is distinct from v_offer.id
    and lower(trim(coalesce(po.status, ''))) = 'pending';

  return jsonb_build_object(
    'ok', true,
    'order_id', v_order.id,
    'status', v_order.status,
    'product_offer_id', v_offer.id,
    'reused', v_existing_id is not null
  );
end;
$function$;

REVOKE ALL ON FUNCTION public.batata_fulfill_accepted_price_offer(uuid)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.batata_fulfill_accepted_price_offer(uuid)
  TO authenticated, service_role;

NOTIFY pgrst, 'reload schema';
