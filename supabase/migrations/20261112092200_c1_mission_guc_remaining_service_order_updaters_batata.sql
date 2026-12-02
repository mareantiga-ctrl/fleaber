-- C1 mission · remaining batata_* order updaters get GUC (defense in depth).
CREATE OR REPLACE FUNCTION public.batata_anonymize_account_for_deletion(p_user_id uuid, p_source text DEFAULT 'app'::text, p_confirmation_code text DEFAULT NULL::text, p_facebook_user_id text DEFAULT NULL::text, p_force_pii_only boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_obligations jsonb;
  v_blocked boolean := false;
  v_code text;
  v_status text;
  v_already boolean := false;
  v_products int := 0;
  v_lives int := 0;
  v_fav int := 0;
  v_res int := 0;
begin
  if p_user_id is null then
    raise exception 'user_id_required' using errcode = '22023';
  end if;

  select (p.anonymized_at is not null) into v_already
  from public.profiles p
  where p.id = p_user_id;
  if not found then
    return jsonb_build_object(
      'ok', false,
      'error', 'profile_not_found',
      'user_id', p_user_id
    );
  end if;

  v_code := coalesce(
    nullif(trim(p_confirmation_code), ''),
    'DEL-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 12))
  );

  v_obligations := public.batata_account_has_active_obligations(p_user_id);
  v_blocked := coalesce((v_obligations->>'blocked')::boolean, false);

  if v_blocked and not p_force_pii_only then
    insert into public.account_deletion_requests (
      user_id, facebook_user_id, confirmation_code, source, status, block_reasons, result
    ) values (
      p_user_id,
      nullif(trim(coalesce(p_facebook_user_id, '')), ''),
      v_code,
      coalesce(nullif(trim(p_source), ''), 'app'),
      'blocked_active_obligations',
      v_obligations->'reasons',
      v_obligations
    )
    on conflict (confirmation_code) do update
      set updated_at = now(),
          status = excluded.status,
          block_reasons = excluded.block_reasons,
          result = excluded.result;

    update public.profiles
    set deletion_requested_at = coalesce(deletion_requested_at, now())
    where id = p_user_id;

    return jsonb_build_object(
      'ok', false,
      'blocked', true,
      'status', 'blocked_active_obligations',
      'confirmation_code', v_code,
      'obligations', v_obligations,
      'already_anonymized', v_already
    );
  end if;

  -- PII wipe (sempre quando não bloqueado, ou force_pii_only).
  update public.profiles
  set
    full_name = 'Conta eliminada',
    photo_url = null,
    phone = null,
    phone_verified_at = null,
    location = null,
    shipping_line1 = null,
    shipping_line2 = null,
    shipping_postal_code = null,
    shipping_city = null,
    mb_way = null,
    iban = null,
    external_payments_enabled = false,
    legal_full_name = null,
    hub_bio = null,
    handle = null,
    hub_published = false,
    vacation_mode = true,
    is_live = false,
    deletion_requested_at = coalesce(deletion_requested_at, now()),
    anonymized_at = coalesce(anonymized_at, now())
  where id = p_user_id;

  begin
    update public.products
    set list_on_marketplace = false,
        is_sold = true
    where seller_id = p_user_id
      and coalesce(list_on_marketplace, true) = true;
    get diagnostics v_products = row_count;
  exception when others then
    v_products := 0;
  end;

  begin
    update public.lives
    set is_active = false,
        status = 'ended',
        ended_at = coalesce(ended_at, now())
    where coalesce(seller_id, vendedor_id) = p_user_id
      and coalesce(is_active, false) = true;
    get diagnostics v_lives = row_count;
  exception when others then
    v_lives := 0;
  end;

  begin
    delete from public.favorites where user_id = p_user_id;
    get diagnostics v_fav = row_count;
  exception when others then
    v_fav := 0;
  end;

  -- Cancelar só holds pré-pago (não pagos).
  begin
  perform set_config('batata.allow_internal_order_cols', '1', true);
    update public.orders
    set status = 'cancelado'
    where (buyer_id = p_user_id or seller_id = p_user_id)
      and lower(trim(coalesce(status, ''))) in (
        'reserva_pendente', 'reservado', 'pendente',
        'aguarda_confirmacao', 'aguarda_pagamento'
      )
      and coalesce(amount_paid_cents, 0) = 0
      and coalesce(nullif(trim(stripe_payment_intent_id), ''), '') = '';
    get diagnostics v_res = row_count;
  exception when others then
    v_res := 0;
  end;

  begin
    update public.live_reservation_requests
    set status = 'cancelled'
    where (buyer_id = p_user_id or seller_id = p_user_id)
      and lower(trim(coalesce(status, ''))) in ('pending', 'accepted');
  exception when others then
    null;
  end;

  v_status := case
    when v_blocked and p_force_pii_only then 'manual_review'
    else 'anonymized'
  end;

  insert into public.account_deletion_requests (
    user_id, facebook_user_id, confirmation_code, source, status, block_reasons, result
  ) values (
    p_user_id,
    nullif(trim(coalesce(p_facebook_user_id, '')), ''),
    v_code,
    coalesce(nullif(trim(p_source), ''), 'app'),
    v_status,
    case when v_blocked then v_obligations->'reasons' else null end,
    jsonb_build_object(
      'products_unlisted', v_products,
      'lives_ended', v_lives,
      'favorites_removed', v_fav,
      'prepay_orders_cancelled', v_res,
      'obligations', v_obligations,
      'already_anonymized', v_already
    )
  )
  on conflict (confirmation_code) do update
    set updated_at = now(),
        status = excluded.status,
        result = excluded.result;

  return jsonb_build_object(
    'ok', true,
    'blocked', v_blocked,
    'status', v_status,
    'confirmation_code', v_code,
    'user_id', p_user_id,
    'products_unlisted', v_products,
    'lives_ended', v_lives,
    'favorites_removed', v_fav,
    'prepay_orders_cancelled', v_res,
    'already_anonymized', v_already,
    'ban_auth_recommended', true
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.batata_apply_stripe_dispute_freeze(p_stripe_dispute_id text, p_order_id uuid, p_seller_id uuid, p_amount_cents integer, p_status text, p_reason text, p_charge_id text, p_payment_intent_id text, p_stripe_event_id text, p_evidence_due_by timestamp with time zone, p_raw jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_eur numeric(12, 2);
  v_row public.stripe_disputes%rowtype;
  v_bal numeric(12, 2);
  v_held numeric(12, 2);
  v_freeze numeric(12, 2);
  v_debt numeric(12, 2) := 0;
  v_already numeric(12, 2) := 0;
begin
  if p_stripe_dispute_id is null or length(trim(p_stripe_dispute_id)) < 3 then
    return jsonb_build_object('ok', false, 'error', 'invalid_dispute_id');
  end if;
  if p_amount_cents is null or p_amount_cents < 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_amount');
  end if;

  v_eur := round(p_amount_cents::numeric / 100.0, 2);

  select * into v_row
  from public.stripe_disputes
  where stripe_dispute_id = trim(p_stripe_dispute_id)
  for update;

  if found then
    -- Idempotência: mesmo event_id → no-op
    if p_stripe_event_id is not null
       and v_row.stripe_event_id is not distinct from p_stripe_event_id then
      return jsonb_build_object(
        'ok', true, 'idempotent', true, 'dispute_id', v_row.id
      );
    end if;
    v_already := coalesce(v_row.frozen_eur, 0);
    update public.stripe_disputes
    set status = coalesce(p_status, status),
        reason = coalesce(p_reason, reason),
        amount_cents = p_amount_cents,
        evidence_due_by = coalesce(p_evidence_due_by, evidence_due_by),
        stripe_event_id = coalesce(p_stripe_event_id, stripe_event_id),
        raw_summary = coalesce(p_raw, raw_summary),
        updated_at = now()
    where id = v_row.id;
  else
    insert into public.stripe_disputes (
      stripe_dispute_id, charge_id, payment_intent_id, order_id, seller_id,
      amount_cents, status, reason, evidence_due_by, stripe_event_id, raw_summary
    ) values (
      trim(p_stripe_dispute_id), p_charge_id, p_payment_intent_id, p_order_id,
      p_seller_id, p_amount_cents, coalesce(p_status, 'needs_response'),
      p_reason, p_evidence_due_by, p_stripe_event_id, coalesce(p_raw, '{}'::jsonb)
    )
    returning * into v_row;
  end if;

  -- Congelar só o diferencial ainda não frozen
  v_freeze := greatest(v_eur - v_already, 0);

  if p_seller_id is not null and v_freeze > 0 then
    perform public.batata_ensure_wallet(p_seller_id);
    select balance, coalesce(held_balance, 0)
      into v_bal, v_held
    from public.wallets where id = p_seller_id for update;

    if v_bal - v_held >= v_freeze then
      update public.wallets
      set held_balance = coalesce(held_balance, 0) + v_freeze,
          updated_at = now()
      where id = p_seller_id;
    else
      v_debt := v_freeze - greatest(v_bal - v_held, 0);
      update public.wallets
      set held_balance = coalesce(held_balance, 0) + greatest(v_bal - v_held, 0),
          recovery_debt = coalesce(recovery_debt, 0) + v_debt,
          updated_at = now()
      where id = p_seller_id;
      v_freeze := greatest(v_bal - v_held, 0);
    end if;

    update public.stripe_disputes
    set frozen_eur = coalesce(frozen_eur, 0) + v_freeze,
        recovery_eur = coalesce(recovery_eur, 0) + v_debt,
        updated_at = now()
    where id = v_row.id;

    insert into public.wallet_transactions (wallet_id, amount, type, description)
    values (
      p_seller_id, 0, 'hold_dispute',
      'Retenção disputa Stripe ' || trim(p_stripe_dispute_id) ||
      ' (+' || v_freeze::text || '€ held)'
    );
  end if;

  if p_order_id is not null then
  perform set_config('batata.allow_internal_order_cols', '1', true);
    update public.orders
    set stripe_dispute_id = trim(p_stripe_dispute_id),
        stripe_dispute_amount_cents = p_amount_cents,
        stripe_dispute_status = coalesce(p_status, stripe_dispute_status),
        funds_hold_until = greatest(
          coalesce(funds_hold_until, now()),
          now() + interval '30 days'
        )
    where id = p_order_id;
  end if;

  return jsonb_build_object(
    'ok', true,
    'dispute_id', v_row.id,
    'frozen_eur', v_freeze,
    'recovery_eur', v_debt
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.batata_clawback_seller_release_for_dispute(p_order_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_order public.orders%rowtype;
  v_amt numeric := 0;
  v_role text := coalesce(auth.role(), '');
  v_uid uuid := auth.uid();
  v_has_open_dispute boolean := false;
  v_dispute_engine boolean :=
    coalesce(current_setting('batata.dispute_engine', true), '') = '1';
begin
  if p_order_id is null then
    return false;
  end if;

  -- RPC directa: apenas service_role (EXECUTE revogado a anon/authenticated).
  -- Trigger de disputa define batata.dispute_engine=1 (BEFORE INSERT — a linha
  -- ainda não existe; não exigir EXISTS aqui nesse caminho).
  if v_role is distinct from 'service_role' and not v_dispute_engine then
    raise exception 'clawback_forbidden' using errcode = '42501';
  end if;

  if v_role = 'service_role' and not v_dispute_engine then
    select exists (
      select 1
      from public.order_disputes d
      where d.order_id = p_order_id
        and lower(trim(coalesce(d.status, ''))) is distinct from 'recusada'
        and lower(trim(coalesce(d.status, ''))) is distinct from 'resolvida'
        and lower(trim(coalesce(d.status, ''))) is distinct from 'fechada'
    ) into v_has_open_dispute;
    if not v_has_open_dispute then
      raise exception 'clawback_requires_open_dispute' using errcode = '42501';
    end if;
  end if;

  perform set_config('batata.wallet_internal', '1', true);
  perform pg_advisory_xact_lock(
    ('x' || substr(md5(p_order_id::text), 1, 16))::bit(64)::bigint
  );

  select * into v_order from public.orders where id = p_order_id for update;
  if v_order.id is null or v_order.wallet_release_processed_at is null then
    return false;
  end if;

  select coalesce(sum(amount), 0) into v_amt
  from public.wallet_transactions
  where order_id = p_order_id
    and type = 'venda'
    and amount > 0;

  if v_amt <= 0 then
    return false;
  end if;

  if exists (
    select 1 from public.wallet_transactions
    where order_id = p_order_id
      and type = 'estorno'
      and amount >= v_amt
  ) then
    return false;
  end if;

  insert into public.wallet_transactions (
    wallet_id, order_id, amount, type, description
  ) values (
    v_order.seller_id,
    p_order_id,
    v_amt,
    'estorno',
    'Clawback: disputa aberta após libertação'
  );

  update public.wallets
     set balance = round(balance - v_amt, 2)
   where id = v_order.seller_id;

  perform set_config('batata.allow_internal_order_cols', '1', true);
  update public.orders
     set wallet_release_processed_at = null
   where id = p_order_id;

  return true;
end;
$function$;

CREATE OR REPLACE FUNCTION public.batata_commerce_seal_attempt_orders_shipping(p_attempt_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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

  if v_method like '%mão%' or v_method like '%mao%' or v_method like '%hand%' then
    v_mod := 'hand';
  elsif nullif(trim(coalesce(v_att.delivery_point_ref, '')), '') is not null then
    v_mod := 'shop_to_shop';
  else
    v_mod := 'shop_to_home';
  end if;

  if v_mod = 'hand' then
  perform set_config('batata.allow_internal_order_cols', '1', true);
    update public.orders o
    set shipping_cents_charged = 0,
        shipping_modality = 'hand',
        dpd_service = 'hand'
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

  -- Por encomenda: peso INDIVIDUAL da linha; charged = TOTAL do envio (uma vez partilhado).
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

    update public.orders o
    set
      shipping_cents_charged = v_ship,
      -- individual (linha)
      shipping_weight_kg = v_line_kg,
      shipping_weight_band = v_line_band,
      -- total do envio (cobrança / DPD) — mesmo total em todas as linhas do attempt
      shipping_weight_charged_kg = v_total_kg,
      shipping_weight_charged_band = v_band,
      shipping_modality = v_mod,
      dpd_service = v_mod,
      delivery_point_ref = case
        when v_mod = 'shop_to_shop' then coalesce(o.delivery_point_ref, v_att.delivery_point_ref)
        else null
      end
    where o.id = r.order_id;
  end loop;
end;
$function$;

CREATE OR REPLACE FUNCTION public.batata_expire_commerce_attempt_after_stripe(p_attempt_id uuid, p_stripe_status text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_role text := coalesce(auth.role(), '');
  v_att public.commerce_checkout_attempts%rowtype;
  v_h int := 0;
  v_o int := 0;
  v_st text := lower(trim(coalesce(p_stripe_status, '')));
  v_has_pi boolean;
  v_proof_pi text;
begin
  if v_role is distinct from 'service_role' then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if p_attempt_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_args');
  end if;

  select * into v_att
  from public.commerce_checkout_attempts
  where id = p_attempt_id
  for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;

  v_has_pi := nullif(trim(coalesce(v_att.stripe_payment_intent_id, '')), '') is not null
    or nullif(trim(coalesce(v_att.stripe_checkout_session_id, '')), '') is not null;

  if v_st in ('paid', 'complete', 'payment_succeeded', 'succeeded') then
    if not public.batata_stripe_has_verified_op(
      'checkout_paid_skip_expire', p_attempt_id::text, null, null, null, null, p_attempt_id
    ) then
      return jsonb_build_object('ok', false, 'error', 'stripe_paid_skip_not_verified');
    end if;
    update public.commerce_checkout_expire_queue
    set processed_at = timezone('utc', now()),
        stripe_status = v_st,
        last_error = null,
        locked_at = null,
        lock_token = null,
        result = jsonb_build_object('ok', true, 'skipped', true, 'reason', 'paid')
    where attempt_id = p_attempt_id;
    return jsonb_build_object('ok', true, 'skipped', true, 'reason', 'paid');
  end if;

  if not public.batata_stripe_expire_status_is_terminal_safe(v_st) then
    return jsonb_build_object(
      'ok', false, 'error', 'stripe_status_not_terminal_safe', 'status', v_st
    );
  end if;

  if not public.batata_stripe_has_verified_op(
    'checkout_expire_ok', p_attempt_id::text, null, null, null, null, p_attempt_id
  ) then
    return jsonb_build_object('ok', false, 'error', 'stripe_expire_not_verified');
  end if;

  if not exists (
    select 1 from public.batata_stripe_verified_ops v
    where v.op_kind = 'checkout_expire_ok'
      and v.stripe_object_id = p_attempt_id::text
      and v.attempt_id = p_attempt_id
      and lower(trim(coalesce(v.payload->>'stripe_status', ''))) = v_st
  ) then
    return jsonb_build_object('ok', false, 'error', 'expire_proof_status_mismatch');
  end if;

  select lower(trim(coalesce(v.payload->>'pi_status', '')))
    into v_proof_pi
  from public.batata_stripe_verified_ops v
  where v.op_kind = 'checkout_expire_ok'
    and v.stripe_object_id = p_attempt_id::text
    and v.attempt_id = p_attempt_id
    and lower(trim(coalesce(v.payload->>'stripe_status', ''))) = v_st
  limit 1;

  if v_has_pi and v_st is distinct from 'no_stripe_objects' then
    if not exists (
      select 1 from public.batata_stripe_verified_ops v
      where v.op_kind = 'checkout_expire_ok'
        and v.stripe_object_id = p_attempt_id::text
        and coalesce((v.payload->>'pi_inspected')::boolean, false) is true
    ) then
      return jsonb_build_object('ok', false, 'error', 'payment_intent_not_confirmed');
    end if;

    if coalesce(v_proof_pi, '') in (
      'processing', 'requires_action', 'requires_confirmation',
      'requires_payment_method', 'requires_capture', 'succeeded'
    ) then
      return jsonb_build_object(
        'ok', false,
        'error', 'payment_intent_not_terminal_for_expire',
        'pi_status', v_proof_pi
      );
    end if;
  end if;

  if v_att.status = 'payment_succeeded' then
    return jsonb_build_object('ok', true, 'skipped', true, 'reason', 'already_succeeded');
  end if;

  update public.commerce_checkout_holds
  set status = 'released', released_at = timezone('utc', now())
  where attempt_id = p_attempt_id and status = 'active';
  get diagnostics v_h = row_count;

  update public.commerce_checkout_attempts
  set status = 'timed_out', updated_at = timezone('utc', now())
  where id = p_attempt_id
    and status is distinct from 'payment_succeeded';

  perform set_config('batata.allow_internal_order_cols', '1', true);
  update public.orders o
  set status = 'cancelado', expiry_reason = 'payment_processing'
  where o.checkout_attempt_id = p_attempt_id
    and lower(trim(coalesce(o.status, ''))) in (
      'reserva_pendente', 'pendente', 'aguarda_pagamento',
      'aguarda_confirmacao', 'reservado'
    );
  get diagnostics v_o = row_count;

  update public.commerce_checkout_expire_queue
  set processed_at = timezone('utc', now()),
      stripe_status = v_st,
      last_error = null,
      locked_at = null,
      lock_token = null,
      result = jsonb_build_object('ok', true, 'holds_released', v_h, 'orders_cancelled', v_o)
  where attempt_id = p_attempt_id;

  return jsonb_build_object(
    'ok', true, 'holds_released', v_h, 'orders_cancelled', v_o, 'status', 'timed_out'
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.batata_expire_shipping_deltas_and_deadlines(p_now timestamp with time zone DEFAULT timezone('utc'::text, now()), p_limit integer DEFAULT 40)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_auto boolean := public.batata_flag_enabled('order_ship_deadline_autocancel_enabled');
  r record;
  v_n_delta integer := 0;
  v_n_ship integer := 0;
  v_ids uuid[] := '{}';
begin
  if not v_auto then
    return jsonb_build_object(
      'ok', true,
      'skipped', true,
      'reason', 'order_ship_deadline_autocancel_enabled=false'
    );
  end if;

  for r in
    select a.* from public.order_shipping_adjustments a
    where a.status = 'pending' and a.expires_at <= p_now
    order by a.expires_at
    limit greatest(p_limit, 1)
    for update skip locked
  loop
    update public.order_shipping_adjustments set
      status = 'expired', cancelled_at = p_now, cancel_reason = 'buyer_48h_expired',
      updated_at = p_now
    where id = r.id;
  perform set_config('batata.allow_internal_order_cols', '1', true);
    update public.orders set
      shipping_delta_status = 'expired',
      weight_confirm_status = 'expired'
    where id = r.order_id and lower(coalesce(status, '')) in ('pago', 'premio_rifa');
    v_ids := array_append(v_ids, r.order_id);
    v_n_delta := v_n_delta + 1;
  end loop;

  for r in
    select o.id from public.orders o
    where public.batata_flag_enabled('order_ship_deadline_enabled')
      and o.ship_by_at is not null
      and o.ship_clock_paused_at is null
      and o.ship_by_at <= p_now
      and lower(coalesce(o.status, '')) in ('pago', 'premio_rifa')
    order by o.ship_by_at
    limit greatest(p_limit, 1)
    for update skip locked
  loop
    v_ids := array_append(v_ids, r.id);
    v_n_ship := v_n_ship + 1;
  end loop;

  return jsonb_build_object(
    'ok', true,
    'delta_expired', v_n_delta,
    'ship_overdue', v_n_ship,
    'order_ids_need_refund_cancel', to_jsonb(v_ids)
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.batata_expire_stale_commerce_checkouts(p_limit integer DEFAULT 100)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_role text := coalesce(auth.role(), '');
  r record;
  v_n int := 0;
  v_queued int := 0;
  v_direct int := 0;
  v_h int;
  v_o int;
  v_lim int := greatest(1, least(coalesce(p_limit, 100), 500));
  v_has_stripe boolean;
begin
  -- Edge JWT → service_role; pg_cron → current_user=postgres, auth.role() empty.
  if v_role is distinct from 'service_role'
     and current_user is distinct from 'postgres' then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  for r in
    select a.id, a.status, a.stripe_checkout_session_id, a.stripe_payment_intent_id
    from public.commerce_checkout_attempts a
    where a.expires_at is not null
      and a.expires_at < timezone('utc', now())
      and lower(trim(coalesce(a.status, ''))) in (
        'drafted', 'payment_started_valid', 'payment_processing', 'awaiting_payment'
      )
    order by a.expires_at asc
    limit v_lim
    for update skip locked
  loop
    -- Stripe evidence = real provider IDs only (NOT status alone).
    v_has_stripe :=
      nullif(trim(coalesce(r.stripe_checkout_session_id, '')), '') is not null
      or nullif(trim(coalesce(r.stripe_payment_intent_id, '')), '') is not null;

    if v_has_stripe then
      insert into public.commerce_checkout_expire_queue (attempt_id, reason, next_retry_at)
      values (r.id, 'needs_stripe_terminal_reconcile', timezone('utc', now()))
      on conflict (attempt_id) do update
        set next_retry_at = case
          when commerce_checkout_expire_queue.processed_at is null
            then least(
              coalesce(commerce_checkout_expire_queue.next_retry_at, timezone('utc', now())),
              timezone('utc', now())
            )
          else commerce_checkout_expire_queue.next_retry_at
        end
      where commerce_checkout_expire_queue.processed_at is null;
      v_queued := v_queued + 1;
      v_n := v_n + 1;
      continue;
    end if;

    update public.commerce_checkout_holds
    set status = 'released', released_at = timezone('utc', now())
    where attempt_id = r.id and status = 'active';
    get diagnostics v_h = row_count;

    update public.commerce_checkout_attempts
    set status = 'timed_out', updated_at = timezone('utc', now())
    where id = r.id and status is distinct from 'payment_succeeded';

  perform set_config('batata.allow_internal_order_cols', '1', true);
    update public.orders o
    set status = 'cancelado', expiry_reason = 'payment_processing'
    where o.checkout_attempt_id = r.id
      and lower(trim(coalesce(o.status, ''))) in (
        'reserva_pendente', 'pendente', 'aguarda_pagamento',
        'aguarda_confirmacao', 'reservado'
      );
    get diagnostics v_o = row_count;

    v_direct := v_direct + 1;
    v_n := v_n + 1;
  end loop;

  return jsonb_build_object(
    'ok', true,
    'scanned', v_n,
    'queued_for_stripe_reconcile', v_queued,
    'expired_direct_no_stripe', v_direct
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.batata_live_reconcile_stripe_order(p_order_id uuid, p_reservation_request_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_order public.orders%rowtype;
  v_request_id uuid;
  v_req public.live_reservation_requests%rowtype;
  v_convert jsonb;
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_captured boolean := false;
begin
  select * into v_order from public.orders where id = p_order_id;
  if v_order.id is null then
    return jsonb_build_object('ok', false, 'error', 'order_not_found');
  end if;

  v_captured :=
    coalesce(v_order.amount_paid_cents, 0) > 0
    or coalesce(nullif(trim(v_order.stripe_payment_intent_id), ''), '') <> '';

  if not v_captured then
    return jsonb_build_object('ok', false, 'error', 'order_not_captured');
  end if;

  if lower(trim(coalesce(v_order.status, ''))) not in (
    'pago', 'enviado', 'entregue', 'concluido'
  ) then
    return jsonb_build_object(
      'ok', false, 'error', 'order_not_paid', 'status', v_order.status
    );
  end if;

  if v_role is distinct from 'service_role' then
    if v_uid is null or v_role is distinct from 'authenticated' then
      return jsonb_build_object('ok', false, 'error', 'not_allowed');
    end if;
    if v_uid is distinct from v_order.buyer_id
       and v_uid is distinct from v_order.seller_id
       and not public.batata_staff_has_permission(
         v_order.seller_id, 'can_manage_reservations'
       ) then
      return jsonb_build_object('ok', false, 'error', 'not_allowed');
    end if;
  end if;

  v_request_id := p_reservation_request_id;

  if v_request_id is null and v_order.live_id is not null then
    select r.id into v_request_id
    from public.live_reservation_requests r
    where r.live_id = v_order.live_id
      and r.buyer_id = v_order.buyer_id
      and r.source = 'fleaber_live'
      and r.status in ('pending', 'accepted')
      and (
        v_order.live_item_id is null
        or r.live_item_id = v_order.live_item_id
      )
      and coalesce(r.notes, '') ilike (
        '%stripe_checkout:' || p_order_id::text || '%'
      )
    order by r.queue_position nulls last, r.created_at asc
    limit 1;
  end if;

  if v_request_id is null and v_order.live_id is not null then
    select r.id into v_request_id
    from public.live_reservation_requests r
    where r.live_id = v_order.live_id
      and r.buyer_id = v_order.buyer_id
      and r.source = 'fleaber_live'
      and r.status in ('pending', 'accepted')
      and (
        v_order.live_item_id is null
        or r.live_item_id = v_order.live_item_id
      )
    order by r.queue_position nulls last, r.created_at asc
    limit 1;
  end if;

  for v_req in
    select *
    from public.live_reservation_requests r
    where r.status in ('pending', 'accepted')
      and (
        (v_request_id is not null and r.id = v_request_id)
        or coalesce(r.notes, '') ilike (
          '%stripe_checkout:' || p_order_id::text || '%'
        )
      )
    order by r.queue_position nulls last, r.created_at asc
  loop
  perform set_config('batata.allow_internal_order_cols', '1', true);
    update public.orders o
    set
      live_id = coalesce(o.live_id, v_req.live_id),
      live_item_id = coalesce(o.live_item_id, v_req.live_item_id),
      seller_id = coalesce(o.seller_id, v_req.seller_id)
    where o.id = p_order_id;
    select * into v_order from public.orders where id = p_order_id;

    v_convert := public.batata_live_reservation_stripe_convert(
      v_req.id, p_order_id
    );
    if coalesce((v_convert->>'ok')::boolean, false) then
      return v_convert || jsonb_build_object('reconciled', true);
    end if;
  end loop;

  if v_order.live_id is not null
     and v_order.live_item_id is not null
     and v_order.buyer_id is not null then
    if not exists (
      select 1 from public.live_reservation_requests r
      where r.live_id = v_order.live_id
        and r.buyer_id = v_order.buyer_id
        and r.live_item_id = v_order.live_item_id
        and r.status = 'converted'
        and (
          coalesce(r.notes, '') ilike ('%stripe_paid:' || p_order_id::text || '%')
          or coalesce(r.notes, '') ilike (
            '%stripe_paid_direct:' || p_order_id::text || '%'
          )
        )
    ) then
      insert into public.live_reservation_requests (
        live_id, live_item_id, seller_id, buyer_id,
        requested_qty, source, status, notes
      ) values (
        v_order.live_id, v_order.live_item_id, v_order.seller_id, v_order.buyer_id,
        greatest(coalesce(v_order.quantity, 1), 1),
        'fleaber_live', 'converted',
        'stripe_paid_direct:' || p_order_id::text
      );
    end if;

    return jsonb_build_object(
      'ok', true, 'direct_insert', true, 'live_item_id', v_order.live_item_id
    );
  end if;

  return jsonb_build_object('ok', false, 'error', 'no_request_to_convert');
end;
$function$;

CREATE OR REPLACE FUNCTION public.batata_process_partial_refund_dispute(p_order_id uuid, p_refund_percent numeric DEFAULT NULL::numeric)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_order public.orders%rowtype;
  v_total numeric;
  v_remaining numeric;
  v_percent numeric;
  v_refund numeric;
  v_commission numeric;
  v_seller_amount numeric;
  v_buyer_done boolean := false;
  v_seller_done boolean := false;
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_dispute public.order_disputes%rowtype;
  v_status text;
  v_platform boolean := false;
  v_captured boolean := false;
begin
  perform set_config('batata.wallet_internal', '1', true);
  perform pg_advisory_xact_lock(
    ('x' || substr(md5(p_order_id::text), 1, 16))::bit(64)::bigint
  );

  if p_order_id is null then return false; end if;

  if v_role is distinct from 'authenticated'
     and v_role is distinct from 'service_role'
  then
    raise exception 'not_allowed' using errcode = '42501';
  end if;

  select * into v_order from public.orders where id = p_order_id for update;
  if not found or v_order.buyer_id is null or v_order.seller_id is null then
    return false;
  end if;

  if v_role = 'authenticated' then
    if v_uid is null or v_uid is distinct from v_order.buyer_id then
      raise exception 'not_allowed' using errcode = '42501';
    end if;
  end if;

  if v_order.wallet_refund_processed_at is not null then
    return false;
  end if;

  if coalesce(nullif(trim(v_order.stripe_refund_id), ''), '') <> '' then
    raise exception 'stripe_refund_already_exists';
  end if;

  v_status := lower(trim(coalesce(v_order.status, '')));
  if v_status not in (
    'pago', 'enviado', 'entregue', 'concluido',
    'pedido_devolucao', 'em_devolucao', 'devolucao_entregue',
    'disputa_devolucao_vendedor'
  ) then
    raise exception 'order_not_paid_for_refund';
  end if;

  v_platform := public.batata_is_platform_payment(v_order.payment_method);
  v_captured :=
    coalesce(v_order.amount_paid_cents, 0) > 0
    or coalesce(nullif(trim(v_order.stripe_payment_intent_id), ''), '') <> '';

  v_total := public.batata_order_wallet_base_eur(v_order);
  if v_total <= 0 then
    raise exception 'no_platform_funds_for_wallet_refund';
  end if;

  if v_order.wallet_release_processed_at is not null then
    perform public.batata_clawback_seller_wallet_for_order(v_order.id);
  end if;

  select * into v_order from public.orders where id = p_order_id for update;
  v_remaining := public.batata_order_wallet_remaining_eur(v_order);
  if v_remaining <= 0 then
    raise exception 'no_wallet_remaining_for_refund';
  end if;

  select * into v_dispute
  from public.order_disputes d
  where d.order_id = p_order_id
    and d.seller_refund_percent is not null
    and d.seller_refund_percent > 0
    and d.seller_offer_set_by is not null
    and d.seller_offer_set_by = v_order.seller_id
    and lower(coalesce(d.status, '')) is distinct from 'recusada'
    and lower(coalesce(d.seller_offer_type, '')) in (
      'partial_refund', 'return_and_partial_refund'
    )
  order by d.created_at desc limit 1;

  if not found then
    raise exception 'dispute_refund_offer_required';
  end if;

  v_percent := least(greatest(v_dispute.seller_refund_percent, 0), 100);
  if p_refund_percent is not null then
    null; -- ignorado: autoridade = oferta vendedor
  end if;

  if v_percent >= 100 and v_platform and v_captured
     and coalesce(nullif(trim(v_order.stripe_refund_id), ''), '') = '' then
    raise exception 'dispute_full_refund_requires_stripe' using errcode = '42501';
  end if;

  -- ZIP226: incluir `pago` — pagamento Stripe capturado nunca credita carteira
  -- sem prova financeira (stripe_refund_id). Lista vazia / ambígua ≠ crédito.
  if v_platform and v_captured
     and coalesce(nullif(trim(v_order.stripe_refund_id), ''), '') = ''
     and v_status in (
       'pago', 'enviado', 'entregue', 'concluido',
       'pedido_devolucao', 'em_devolucao', 'devolucao_entregue',
       'disputa_devolucao_vendedor'
     ) then
    raise exception 'dispute_partial_refund_requires_stripe' using errcode = '42501';
  end if;

  v_refund := round(least(v_total, v_remaining) * v_percent / 100.0, 2);
  v_commission := public.batata_order_commission_amount(v_total);
  v_seller_amount := greatest(
    least(v_remaining - v_refund, greatest(v_total - v_refund - v_commission, 0)),
    0
  );

  if v_refund > 0 then
    v_buyer_done := public.batata_credit_wallet_once(
      v_order.buyer_id, v_order.id, v_refund, 'reembolso',
      'Reembolso parcial disputa #' || left(v_order.id::text, 8)
    );
  else
    v_buyer_done := true;
  end if;

  if v_seller_amount > 0 then
    v_seller_done := public.batata_credit_wallet_once(
      v_order.seller_id, v_order.id, v_seller_amount, 'venda',
      'Venda residual após disputa #' || left(v_order.id::text, 8)
    );
  else
    v_seller_done := true;
  end if;

  if v_buyer_done then
  perform set_config('batata.allow_internal_order_cols', '1', true);
    update public.orders
    set wallet_refund_processed_at = now(),
        wallet_release_processed_at = coalesce(wallet_release_processed_at, now())
    where id = v_order.id;
  end if;

  return v_buyer_done and v_seller_done;
end;
$function$;

CREATE OR REPLACE FUNCTION public.batata_release_stripe_dispute_freeze(p_stripe_dispute_id text, p_final_status text, p_stripe_event_id text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_row public.stripe_disputes%rowtype;
  v_unhold numeric(12, 2);
begin
  select * into v_row
  from public.stripe_disputes
  where stripe_dispute_id = trim(p_stripe_dispute_id)
  for update;

  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;

  if p_stripe_event_id is not null
     and v_row.stripe_event_id is not distinct from p_stripe_event_id
     and lower(coalesce(v_row.status, '')) = lower(coalesce(p_final_status, '')) then
    return jsonb_build_object('ok', true, 'idempotent', true);
  end if;

  v_unhold := coalesce(v_row.frozen_eur, 0);

  if v_row.seller_id is not null and v_unhold > 0
     and lower(coalesce(p_final_status, '')) in ('won', 'warning_closed') then
    update public.wallets
    set held_balance = greatest(coalesce(held_balance, 0) - v_unhold, 0),
        updated_at = now()
    where id = v_row.seller_id;

    update public.stripe_disputes
    set frozen_eur = 0, status = p_final_status,
        stripe_event_id = coalesce(p_stripe_event_id, stripe_event_id),
        updated_at = now()
    where id = v_row.id;
  elsif lower(coalesce(p_final_status, '')) in ('lost', 'charge_refunded') then
    -- Mantém held até recovery; marca status
    update public.stripe_disputes
    set status = p_final_status,
        stripe_event_id = coalesce(p_stripe_event_id, stripe_event_id),
        updated_at = now()
    where id = v_row.id;
  else
    update public.stripe_disputes
    set status = coalesce(p_final_status, status),
        stripe_event_id = coalesce(p_stripe_event_id, stripe_event_id),
        updated_at = now()
    where id = v_row.id;
  end if;

  if v_row.order_id is not null then
  perform set_config('batata.allow_internal_order_cols', '1', true);
    update public.orders
    set stripe_dispute_status = coalesce(p_final_status, stripe_dispute_status)
    where id = v_row.order_id;
  end if;

  return jsonb_build_object('ok', true, 'unheld_eur', v_unhold);
end;
$function$;

