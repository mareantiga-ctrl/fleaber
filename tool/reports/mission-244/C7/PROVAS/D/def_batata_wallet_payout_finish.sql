CREATE OR REPLACE FUNCTION public.batata_wallet_payout_finish(p_idempotency_key text, p_stripe_transfer_id text, p_failed boolean DEFAULT false, p_amount_cents integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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

  v_expected_cents := round(v_row.amount_eur * 100)::integer;

  if p_failed then
    if not public.batata_stripe_has_verified_op(
      'payout_fail', 'fail:' || v_key, null, null, null, v_key, null
    ) then
      return jsonb_build_object('ok', false, 'error', 'stripe_payout_fail_not_verified');
    end if;
    -- ZIP228: payload tem de trazer evidência Stripe verificável.
    if not public.batata_stripe_payout_fail_evidence_ok(v_key) then
      return jsonb_build_object(
        'ok', false,
        'error', 'stripe_payout_fail_evidence_insufficient'
      );
    end if;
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

  if v_row.status not in ('debited', 'pending_reconcile') then
    return jsonb_build_object(
      'ok', false, 'error', 'payout_status_not_finishable', 'status', v_row.status
    );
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
$function$
