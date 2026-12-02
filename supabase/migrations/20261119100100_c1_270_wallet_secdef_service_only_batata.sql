-- Mission 270 / 269-P0-WALLET-SECDEF
-- Money SECDEF helpers were EXECUTABLE by authenticated via PostgREST without caller gates.
-- Nested SECDEF callers (postgres owner) keep working after REVOKE from authenticated.
-- payout_debit also gets explicit service_role body gate (defense in depth).
-- Triggers: revoke client EXECUTE (triggers still fire).

begin;

-- 1) Credit once — oracle for release/refund SECDEF paths; not a client RPC
revoke all on function public.batata_credit_wallet_once(uuid, uuid, numeric, text, text)
  from public, anon, authenticated;
grant execute on function public.batata_credit_wallet_once(uuid, uuid, numeric, text, text)
  to service_role;

-- 2) Buyer refund ledger — same
do $$
declare
  r record;
begin
  for r in
    select pg_get_function_identity_arguments(p.oid) as args
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname = 'batata_record_buyer_refund_ledger'
  loop
    execute format(
      'revoke all on function public.batata_record_buyer_refund_ledger(%s) from public, anon, authenticated',
      r.args
    );
    execute format(
      'grant execute on function public.batata_record_buyer_refund_ledger(%s) to service_role',
      r.args
    );
  end loop;
end $$;

-- 3) Payout debit — Edge create-connect-account uses service_role
create or replace function public.batata_wallet_payout_debit(
  p_user_id uuid,
  p_amount_cents integer,
  p_idempotency_key text
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  v_eur numeric(12, 2);
  v_new_balance numeric(12, 2);
  v_existing public.wallet_payout_ledger%rowtype;
  v_risk text;
  v_held numeric(12, 2);
  v_role text := coalesce(auth.role(), '');
  v_user text := session_user;
begin
  -- JWT clients must not debit; allow service_role Edge and postgres/cron owners.
  if v_role is distinct from 'service_role'
     and v_user is distinct from 'postgres'
     and v_user is distinct from 'supabase_admin' then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;

  if p_user_id is null or p_amount_cents is null or p_amount_cents <= 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_amount');
  end if;
  if p_idempotency_key is null or length(trim(p_idempotency_key)) < 8 then
    return jsonb_build_object('ok', false, 'error', 'invalid_idempotency_key');
  end if;

  select * into v_existing
  from public.wallet_payout_ledger
  where idempotency_key = trim(p_idempotency_key);

  if found then
    if v_existing.user_id is distinct from p_user_id then
      return jsonb_build_object('ok', false, 'error', 'idempotency_key_foreign');
    end if;
    return jsonb_build_object(
      'ok', true,
      'idempotent', true,
      'status', v_existing.status,
      'stripe_transfer_id', v_existing.stripe_transfer_id,
      'balance_after', v_existing.balance_after,
      'amount_cents', v_existing.amount_cents
    );
  end if;

  select risk_status, coalesce(held_balance, 0)
    into v_risk, v_held
  from public.wallets where id = p_user_id for update;

  if coalesce(v_risk, 'clear') in ('risk_hold', 'under_review', 'permanent_ban') then
    return jsonb_build_object('ok', false, 'error', 'payout_blocked_risk_hold');
  end if;

  v_eur := round((p_amount_cents::numeric) / 100.0, 2);

  update public.wallets
  set balance = balance - v_eur,
      updated_at = now()
  where id = p_user_id
    and (balance - coalesce(held_balance, 0)) >= v_eur
  returning balance into v_new_balance;

  if not found then
    return jsonb_build_object('ok', false, 'error', 'insufficient_balance');
  end if;

  insert into public.wallet_payout_ledger (
    idempotency_key, user_id, amount_cents, amount_eur, status, balance_after
  ) values (
    trim(p_idempotency_key), p_user_id, p_amount_cents, v_eur, 'debited', v_new_balance
  );

  insert into public.wallet_transactions (
    wallet_id, amount, type, description
  ) values (
    p_user_id,
    -v_eur,
    'levantamento',
    'Levantamento pendente ' || trim(p_idempotency_key)
  );

  return jsonb_build_object(
    'ok', true,
    'idempotent', false,
    'status', 'debited',
    'balance_after', v_new_balance,
    'amount_cents', p_amount_cents,
    'amount_eur', v_eur
  );
end;
$fn$;

revoke all on function public.batata_wallet_payout_debit(uuid, integer, text)
  from public, anon, authenticated;
grant execute on function public.batata_wallet_payout_debit(uuid, integer, text)
  to service_role;

-- 4) Trigger helpers — not PostgREST RPCs
revoke all on function public.batata_restore_stock_on_stripe_refund()
  from public, anon, authenticated;
revoke all on function public.batata_orders_guard_pago_with_refund()
  from public, anon, authenticated;

-- 5) mark_consumer_withdrawal already body-gated; still drop anon if present
revoke all on function public.batata_mark_consumer_withdrawal_refunded(uuid)
  from public, anon;
grant execute on function public.batata_mark_consumer_withdrawal_refunded(uuid)
  to authenticated, service_role;

notify pgrst, 'reload schema';

commit;
