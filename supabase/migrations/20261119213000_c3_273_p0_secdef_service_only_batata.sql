-- Mission 273 / C3 — residual P0 after 270 wallet lockdown
-- Equipa A blind: authenticated EXECUTE on destructive/money SECDEFs without caller gates.
-- Edge call sites use service_role (request-account-deletion, stripe-webhook).
-- Nested SECDEF (postgres owner) keeps working after REVOKE from clients.
-- Safe: REVOKE only; no data mutation.

begin;

-- 1) staging nuke family — must never be client-callable on PROD
do $$
declare
  r record;
begin
  for r in
    select p.oid, p.proname, pg_get_function_identity_arguments(p.oid) as args
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname in (
        'staging_nuke_user_data',
        'staging_restore_stock_before_nuke'
      )
  loop
    execute format(
      'revoke all on function public.%I(%s) from public, anon, authenticated',
      r.proname, r.args
    );
    execute format(
      'grant execute on function public.%I(%s) to service_role',
      r.proname, r.args
    );
  end loop;
end $$;

-- 2) Account anonymization — Edge request-account-deletion (service_role)
do $$
declare
  r record;
begin
  for r in
    select pg_get_function_identity_arguments(p.oid) as args
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname = 'batata_anonymize_account_for_deletion'
  loop
    execute format(
      'revoke all on function public.batata_anonymize_account_for_deletion(%s) from public, anon, authenticated',
      r.args
    );
    execute format(
      'grant execute on function public.batata_anonymize_account_for_deletion(%s) to service_role',
      r.args
    );
  end loop;
end $$;

-- 3) Wallet payout fail / debit / clawback — webhook + nested SECDEF only
do $$
declare
  r record;
begin
  for r in
    select p.proname, pg_get_function_identity_arguments(p.oid) as args
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname in (
        'batata_wallet_payout_fail_by_transfer_id',
        'batata_debit_wallet_once',
        'batata_clawback_seller_wallet_for_order'
      )
  loop
    execute format(
      'revoke all on function public.%I(%s) from public, anon, authenticated',
      r.proname, r.args
    );
    execute format(
      'grant execute on function public.%I(%s) to service_role',
      r.proname, r.args
    );
  end loop;
end $$;

commit;
