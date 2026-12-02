-- Mission 274.1 / M273A-P2-005 — re-assert service_role-only on lab/staging/finance helpers
-- (CREATE OR REPLACE can reopen authenticated EXECUTE). Admin RPCs with batata_is_admin() unchanged.

DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT p.proname, pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname IN (
        'batata_lab_clear_all_fm_pending',
        'batata_lab_clear_fm_pending',
        'batata_staging_h_v1_ux_demo_seed',
        'batata_staging_set_fleahub_test_state',
        'batata_record_fleaber_commission_once',
        'batata_record_buyer_purchase_ledger',
        'batata_live_mirror_facebook_chat',
        'batata_emit_user_notification_trusted'
      )
  LOOP
  EXECUTE format(
    'REVOKE ALL ON FUNCTION public.%I(%s) FROM PUBLIC, anon, authenticated',
    r.proname, r.args
  );
  EXECUTE format(
    'GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role',
    r.proname, r.args
  );
  RAISE NOTICE '274.1 service_only %', r.proname;
  END LOOP;
END $$;