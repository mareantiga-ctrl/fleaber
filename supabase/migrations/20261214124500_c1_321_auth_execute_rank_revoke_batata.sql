-- Mission 321 C1 — LM-01376 / LM-01530 / LM-01343
-- Risk-rank: REVOKE authenticated(+anon+public) EXECUTE on
--   (1) trigger-only SECDEFs still granted to clients
--   (2) service-oriented money/ops SECDEFs (anonymize, wallet reconcile, commission, nuke, …)
-- KEEP: batata_is_admin (RLS), gated batata_admin_*, seller_trade_admin_*, pairing create,
--       can_ops_live_item, user revoke_* tokens.
-- Applied on PROD via CredMan apply_auth_execute_revoke_321.py (2026-12-14).
-- This migration is the repo mirror (idempotent).

do $$
declare
  r record;
  v_keep text[] := array[
    'batata_is_admin',
    'batata_is_seller',
    'batata_current_user_id',
    'requesting_user_id',
    'batata_sanitize_reservation_notes',
    'batata_ps_create_pairing',
    'batata_can_ops_live_item',
    'batata_revoke_private_object',
    'batata_revoke_push_token',
    'batata_revoke_seller_device_token',
    'batata_expire_stale_product_offers'
  ];
  v_service text[] := array[
    'batata_anonymize_account_for_deletion',
    'batata_invoke_reconcile_pending_payouts',
    'batata_wallet_payout_list_pending_reconcile',
    'batata_wallet_payout_mark_pending_reconcile',
    'batata_notify_wallet_funds_released',
    'batata_record_fleaber_commission_on_liquidate',
    'batata_record_fleaber_commission_once',
    'batata_expire_stale_commerce_checkouts',
    'batata_debit_wallet_once',
    'batata_clawback_seller_wallet_for_order',
    'batata_wallet_payout_fail_by_transfer_id',
    'staging_nuke_user_data',
    'staging_restore_stock_before_nuke',
    'batata_live_reservation_stripe_convert'
  ];
begin
  -- Trigger-only SECDEFs with authenticated EXECUTE
  for r in
    select distinct p.proname, pg_get_function_identity_arguments(p.oid) as args
    from pg_trigger t
    join pg_proc p on p.oid = t.tgfoid
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and not t.tgisinternal
      and p.prosecdef
      and has_function_privilege('authenticated', p.oid, 'EXECUTE')
      and not (p.proname = any (v_keep))
      and p.proname not like 'batata_admin_%'
      and p.proname not like 'seller_trade_admin_%'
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

  -- Service-only family
  for r in
    select p.proname, pg_get_function_identity_arguments(p.oid) as args
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname = any (v_service)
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

-- Preserve RLS helper
grant execute on function public.batata_is_admin() to anon, authenticated, service_role;
