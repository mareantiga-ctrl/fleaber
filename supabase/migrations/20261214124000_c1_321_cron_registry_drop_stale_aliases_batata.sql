-- Mission 321 C1 / LM-01370 — drop stale function-named cron install aliases
-- that are not present in cron.job (real jobs use shorter names).

BEGIN;

DELETE FROM public.batata_cron_install_status
 WHERE job_name IN (
   'batata_invoke_reconcile_stale_checkouts',
   'batata_invoke_reconcile_pending_payouts'
 )
 AND coalesce(verify_ok, false) = false;

COMMIT;
