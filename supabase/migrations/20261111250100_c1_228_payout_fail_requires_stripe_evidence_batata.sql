-- SUPERSEDED BY ZIP229 (evidence_ok reforçado em 20261111260000) — ZIP228 — recredit payout só com evidência Stripe no ledger (payload).
-- PREPARADO; NÃO aplicar em PROD (STOP SEM GO).
-- Mensagem/reason guardada sem stripe_evidence_verified ≠ prova.

create or replace function public.batata_stripe_payout_fail_evidence_ok(
  p_idempotency_key text
)
returns boolean
language plpgsql
stable
security definer
set search_path to 'public'
as $function$
declare
  v_key text := nullif(trim(coalesce(p_idempotency_key, '')), '');
  v_payload jsonb;
begin
  if v_key is null then
    return false;
  end if;

  select v.payload into v_payload
  from public.batata_stripe_verified_ops v
  where v.op_kind = 'payout_fail'
    and v.stripe_object_id = 'fail:' || v_key
    and v.payout_idempotency_key is not distinct from v_key
  order by v.verified_at desc
  limit 1;

  if not found then
    return false;
  end if;

  if coalesce((v_payload->>'stripe_evidence_verified')::boolean, false) is not true then
    return false;
  end if;
  if coalesce((v_payload->>'search_complete')::boolean, false) is not true then
    return false;
  end if;
  if nullif(trim(coalesce(v_payload->>'stripe_error_type', '')), '') is null
     and nullif(trim(coalesce(v_payload->>'stripe_error_code', '')), '') is null
  then
    return false;
  end if;

  return true;
end;
$function$;

revoke all on function public.batata_stripe_payout_fail_evidence_ok(text)
  from public, anon, authenticated;
grant execute on function public.batata_stripe_payout_fail_evidence_ok(text)
  to service_role;

-- Reforçar finish: p_failed exige evidência Stripe no payload (não só existência da row).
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
$function$;

revoke all on function public.batata_wallet_payout_finish(text, text, boolean, integer)
  from public, anon, authenticated;
grant execute on function public.batata_wallet_payout_finish(text, text, boolean, integer)
  to service_role;

notify pgrst, 'reload schema';
