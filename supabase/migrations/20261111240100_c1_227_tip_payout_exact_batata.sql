-- SUPERSEDED BY ZIP228 — ver tool/reports/228-fecho/APPLY_ORDER.md
-- ZIP227 — tip/payout: prova exacta + amount obrigatório (+ finish aceita pending_reconcile).
-- PREPARADO; NÃO aplicar em PROD (STOP SEM GO). Absorve 224 tip/payout.
-- Grants só depois do CREATE (baseline PROD pode não ter a assinatura ainda).

create or replace function public.batata_settle_live_tip_from_stripe(
  p_tip_id uuid,
  p_stripe_session_id text,
  p_paid_amount_cents integer
)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_tip public.live_tips%rowtype;
  v_note text;
  v_session text;
  v_expected_cents integer;
  v_role text := coalesce(auth.role(), '');
begin
  if v_role is distinct from 'service_role' then
    raise exception 'forbidden_tip_settle' using errcode = '42501';
  end if;

  if p_tip_id is null then
    return false;
  end if;

  v_session := nullif(trim(coalesce(p_stripe_session_id, '')), '');
  if v_session is null or v_session !~ '^cs_[A-Za-z0-9_]+' then
    raise exception 'tip_session_required';
  end if;

  if p_paid_amount_cents is null or p_paid_amount_cents < 100 then
    raise exception 'tip_paid_amount_invalid';
  end if;

  if not public.batata_stripe_has_verified_op(
    'tip_settle', v_session, null, p_tip_id, p_paid_amount_cents, null, null
  ) then
    raise exception 'stripe_tip_not_verified';
  end if;

  select * into v_tip from public.live_tips where id = p_tip_id for update;
  if not found then
    return false;
  end if;

  if v_tip.status = 'completed' then
    if v_tip.stripe_session_id is not null
       and v_tip.stripe_session_id is distinct from v_session then
      raise exception 'tip_already_settled_other_session';
    end if;
    return true;
  end if;

  if v_tip.status <> 'pending' or v_tip.payment_source <> 'stripe' then
    return false;
  end if;

  if v_tip.stripe_session_id is not null
     and v_tip.stripe_session_id is distinct from v_session then
    raise exception 'tip_session_mismatch';
  end if;

  v_expected_cents := round(v_tip.amount * 100)::integer;
  if p_paid_amount_cents is distinct from v_expected_cents then
    raise exception 'tip_amount_mismatch: paid=% expected=%',
      p_paid_amount_cents, v_expected_cents;
  end if;

  v_note := coalesce(v_tip.message, 'Gorjeta em direto');
  perform public.batata_ensure_wallet(v_tip.seller_id);
  perform public.batata_ensure_wallet(v_tip.buyer_id);

  if not public.batata_wallet_apply_tip_once(
    v_tip.seller_id, v_tip.id, v_tip.seller_amount, 'gorjeta_recebida', v_note
  ) then
    return false;
  end if;

  insert into public.wallet_transactions (
    wallet_id, amount, type, description, tip_id
  ) values (
    v_tip.buyer_id, -round(v_tip.amount, 2), 'gorjeta_enviada',
    coalesce(nullif(trim(v_note), ''), 'Gorjeta paga com cartão'), v_tip.id
  )
  on conflict (wallet_id, tip_id, type) where tip_id is not null do nothing;

  update public.live_tips
  set status = 'completed', completed_at = now(), stripe_session_id = v_session
  where id = v_tip.id;

  return true;
end;
$function$;

revoke all on function public.batata_settle_live_tip_from_stripe(uuid, text, integer)
  from public, anon, authenticated;
grant execute on function public.batata_settle_live_tip_from_stripe(uuid, text, integer)
  to service_role;

create or replace function public.batata_wallet_payout_finish(
  p_idempotency_key text,
  p_stripe_transfer_id text,
  p_failed boolean default false,
  p_amount_cents integer default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_row public.wallet_payout_ledger%rowtype;
  v_role text := coalesce(auth.role(), '');
  v_key text := nullif(trim(coalesce(p_idempotency_key, '')), '');
  v_tid text := nullif(trim(coalesce(p_stripe_transfer_id, '')), '');
  v_expected_cents integer;
begin
  if v_role is distinct from 'service_role' then
    raise exception 'forbidden_payout_finish' using errcode = '42501';
  end if;

  if v_key is null then
    return jsonb_build_object('ok', false, 'error', 'missing_idempotency_key');
  end if;

  select * into v_row
  from public.wallet_payout_ledger
  where idempotency_key = v_key
  for update;

  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;

  if v_row.status = 'transferred' then
    return jsonb_build_object(
      'ok', true, 'idempotent', true, 'status', 'transferred',
      'stripe_transfer_id', v_row.stripe_transfer_id
    );
  end if;

  -- Sucesso Stripe só a partir de debited / pending_reconcile (nunca failed).
  if v_row.status not in ('debited', 'pending_reconcile') then
    return jsonb_build_object(
      'ok', false, 'error', 'payout_status_not_finishable', 'status', v_row.status
    );
  end if;

  v_expected_cents := round(v_row.amount_eur * 100)::integer;

  if p_failed then
    if not public.batata_stripe_has_verified_op(
      'payout_fail', 'fail:' || v_key, null, null, null, v_key, null
    ) then
      return jsonb_build_object('ok', false, 'error', 'stripe_payout_fail_not_verified');
    end if;
    -- ZIP227: recredit UMA vez a partir de debited OU pending_reconcile (nunca transferred).
    if v_row.status in ('debited', 'pending_reconcile') then
      update public.wallets
      set balance = balance + v_row.amount_eur, updated_at = now()
      where id = v_row.user_id;
      update public.wallet_payout_ledger
      set status = 'failed',
          reconcile_reason = coalesce(reconcile_reason, 'fail_and_recredit'),
          updated_at = now()
      where idempotency_key = v_row.idempotency_key;
      insert into public.wallet_transactions (wallet_id, amount, type, description)
      values (
        v_row.user_id, v_row.amount_eur, 'reembolso',
        'Reversão levantamento falhado ' || v_row.idempotency_key
      );
    elsif v_row.status = 'failed' then
      return jsonb_build_object('ok', true, 'idempotent', true, 'status', 'failed');
    else
      return jsonb_build_object(
        'ok', false, 'error', 'payout_not_recreditable', 'status', v_row.status
      );
    end if;
    return jsonb_build_object('ok', true, 'status', 'failed');
  end if;

  if v_tid is null or v_tid !~ '^tr_[A-Za-z0-9_]+' then
    return jsonb_build_object('ok', false, 'error', 'invalid_transfer_id');
  end if;

  if p_amount_cents is null or p_amount_cents is distinct from v_expected_cents then
    return jsonb_build_object('ok', false, 'error', 'amount_mismatch');
  end if;

  if not public.batata_stripe_has_verified_op(
    'payout_finish', v_tid, null, null, p_amount_cents, v_key, null
  ) then
    return jsonb_build_object('ok', false, 'error', 'stripe_payout_not_verified');
  end if;

  update public.wallet_payout_ledger
  set status = 'transferred', stripe_transfer_id = v_tid, updated_at = now()
  where idempotency_key = v_row.idempotency_key;

  update public.wallet_transactions
  set description = 'Levantamento para conta bancária (' || v_tid || ')'
  where wallet_id = v_row.user_id
    and type = 'levantamento'
    and description = 'Levantamento pendente ' || v_row.idempotency_key;

  return jsonb_build_object(
    'ok', true, 'status', 'transferred',
    'stripe_transfer_id', v_tid, 'balance_after', v_row.balance_after
  );
end;
$function$;

-- Preferir assinatura 4-arg; dropar 3-arg antiga se existir para forçar amount.
do $$
begin
  execute 'drop function if exists public.batata_wallet_payout_finish(text, text, boolean)';
exception when others then
  raise notice 'drop payout_finish 3arg: %', sqlerrm;
end $$;

revoke all on function public.batata_wallet_payout_finish(text, text, boolean, integer)
  from public, anon, authenticated;
grant execute on function public.batata_wallet_payout_finish(text, text, boolean, integer)
  to service_role;

-- Refund finalize: amount obrigatório + prova exacta (absorve 224 ledger).
create or replace function public.batata_finalize_stripe_order_refund(
  p_order_id uuid,
  p_refund_id text,
  p_payment_intent_id text default null,
  p_session_id text default null,
  p_amount_cents integer default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_role text := coalesce(auth.role(), '');
  v_order public.orders%rowtype;
  v_status text;
  v_terminal text;
  v_refund text := nullif(trim(coalesce(p_refund_id, '')), '');
begin
  if v_role is distinct from 'service_role' then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if p_order_id is null or v_refund is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_args');
  end if;
  if p_amount_cents is null or p_amount_cents <= 0 then
    return jsonb_build_object('ok', false, 'error', 'amount_cents_required');
  end if;
  if v_refund !~ '^re_[A-Za-z0-9]+' then
    return jsonb_build_object('ok', false, 'error', 'invalid_refund_id_format');
  end if;

  if not public.batata_stripe_has_verified_op(
    'refund', v_refund, p_order_id, null, p_amount_cents, null, null
  ) then
    return jsonb_build_object('ok', false, 'error', 'stripe_refund_not_verified');
  end if;

  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'order_not_found');
  end if;

  if nullif(trim(coalesce(p_payment_intent_id, '')), '') is not null
     and nullif(trim(coalesce(v_order.stripe_payment_intent_id, '')), '') is not null
     and trim(p_payment_intent_id) is distinct from trim(v_order.stripe_payment_intent_id)
  then
    return jsonb_build_object('ok', false, 'error', 'payment_intent_mismatch');
  end if;

  v_status := lower(trim(coalesce(v_order.status, '')));
  v_terminal := case when v_status = 'devolvida' then 'devolvida' else 'cancelado' end;

  if nullif(trim(coalesce(v_order.stripe_refund_id, '')), '') is not null then
    if v_order.stripe_refund_id is distinct from v_refund then
      return jsonb_build_object('ok', false, 'error', 'refund_id_mismatch');
    end if;
    return jsonb_build_object(
      'ok', true, 'idempotent', true, 'already_refunded', true,
      'refund_id', v_order.stripe_refund_id, 'status', v_terminal
    );
  end if;

  update public.orders
  set
    stripe_refund_id = v_refund,
    stripe_refunded_at = coalesce(stripe_refunded_at, now()),
    stripe_payment_intent_id = coalesce(
      nullif(trim(coalesce(p_payment_intent_id, '')), ''),
      stripe_payment_intent_id
    ),
    stripe_checkout_session_id = coalesce(
      nullif(trim(coalesce(p_session_id, '')), ''),
      stripe_checkout_session_id
    ),
    amount_paid_cents = coalesce(amount_paid_cents, p_amount_cents),
    status = v_terminal
  where id = p_order_id;

  return jsonb_build_object(
    'ok', true, 'idempotent', false, 'already_refunded', false,
    'refund_id', v_refund, 'status', v_terminal
  );
end;
$function$;

revoke all on function public.batata_finalize_stripe_order_refund(uuid, text, text, text, integer)
  from public, anon, authenticated;
grant execute on function public.batata_finalize_stripe_order_refund(uuid, text, text, text, integer)
  to service_role;

notify pgrst, 'reload schema';
