-- Mission 268 / C3-F012 + D22-P2-003 — revoke anon EXECUTE on admin-shaped RPCs.
-- Keep authenticated (gated inside by batata_is_admin) + service_role.

DO $$
DECLARE
  r record;
  revoked int := 0;
BEGIN
  FOR r IN
    SELECT p.oid, p.proname, pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND (
        p.proname ILIKE 'batata_admin%'
        OR p.proname ILIKE 'admin_%'
        OR p.proname IN (
          'batata_is_admin',
          'batata_is_platform_admin',
          'batata_find_user_id_by_email'
        )
      )
  LOOP
    BEGIN
      EXECUTE format(
        'REVOKE ALL ON FUNCTION public.%I(%s) FROM anon',
        r.proname,
        r.args
      );
      EXECUTE format(
        'REVOKE ALL ON FUNCTION public.%I(%s) FROM public',
        r.proname,
        r.args
      );
      EXECUTE format(
        'GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated',
        r.proname,
        r.args
      );
      EXECUTE format(
        'GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role',
        r.proname,
        r.args
      );
      revoked := revoked + 1;
    EXCEPTION WHEN OTHERS THEN
      RAISE NOTICE 'skip %(%): %', r.proname, r.args, SQLERRM;
    END;
  END LOOP;
  RAISE NOTICE 'revoked anon on % admin-shaped functions', revoked;
END $$;
