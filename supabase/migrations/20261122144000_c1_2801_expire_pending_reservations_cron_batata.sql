-- Mission 280.1 / F-S2-004 — cron for pending live_reservation_requests TTL.
-- Root cause of residual: expire RPC existed but was never scheduled.

CREATE OR REPLACE FUNCTION public.batata_expire_live_reservation_requests_cron()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  n integer := 0;
BEGIN
  n := public.batata_expire_live_reservation_requests(now());
  RETURN n;
END;
$$;

REVOKE ALL ON FUNCTION public.batata_expire_live_reservation_requests_cron()
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.batata_expire_live_reservation_requests_cron()
  TO service_role;

-- Schedule every 10 minutes (same cadence as other expire jobs)
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'batata_expire_live_reservation_requests') THEN
    PERFORM cron.unschedule('batata_expire_live_reservation_requests');
  END IF;
  PERFORM cron.schedule(
    'batata_expire_live_reservation_requests',
    '*/10 * * * *',
    $cron$select public.batata_expire_live_reservation_requests_cron();$cron$
  );
EXCEPTION WHEN undefined_table THEN
  RAISE NOTICE 'cron.job missing — schedule skipped';
WHEN others THEN
  RAISE NOTICE 'cron schedule: %', SQLERRM;
END $$;

NOTIFY pgrst, 'reload schema';
