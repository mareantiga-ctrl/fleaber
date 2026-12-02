-- Mission 268.1 — close security PARTIALs without blanket revoke of all batata_*.
-- 1) Revoke anon EXECUTE on risk-ranked SECURITY DEFINER RPCs (admin/wallet/refund/…).
-- 2) FORCE RLS on additional money/PII tables.
-- 3) REVOKE SELECT from anon on RLS-enabled tables with zero policies (dead grants).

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
      AND p.prosecdef
      AND (
        p.proname ILIKE '%admin%'
        OR p.proname ILIKE '%refund%'
        OR p.proname ILIKE '%wallet%'
        OR p.proname ILIKE '%payout%'
        OR p.proname ILIKE '%nuke%'
        OR p.proname ILIKE '%anonym%'
        OR p.proname ILIKE '%imperson%'
        OR p.proname ILIKE '%commission%'
        OR p.proname ILIKE '%force_%'
        OR p.proname ILIKE '%override%'
        OR p.proname ILIKE '%delete_user%'
        OR p.proname ILIKE '%ban_%'
        OR p.proname IN (
          'batata_find_user_id_by_email',
          'batata_is_admin',
          'batata_is_platform_admin'
        )
      )
  LOOP
    BEGIN
      EXECUTE format(
        'REVOKE ALL ON FUNCTION public.%I(%s) FROM anon',
        r.proname, r.args
      );
      EXECUTE format(
        'REVOKE ALL ON FUNCTION public.%I(%s) FROM public',
        r.proname, r.args
      );
      EXECUTE format(
        'GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated',
        r.proname, r.args
      );
      EXECUTE format(
        'GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role',
        r.proname, r.args
      );
      revoked := revoked + 1;
    EXCEPTION WHEN OTHERS THEN
      RAISE NOTICE 'skip %: %', r.proname, SQLERRM;
    END;
  END LOOP;
  RAISE NOTICE '268.1 revoked anon on % risk RPCs', revoked;
END $$;

-- FORCE RLS money / identity-adjacent
DO $$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'orders',
    'order_items',
    'fleaber_commissions',
    'checkout_attempts',
    'live_bag_shipping_quotes',
    'wallet_ledger',
    'user_notifications',
    'profiles',
    'products',
    'lives',
    'chats',
    'messages'
  ]
  LOOP
    BEGIN
      EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
      EXECUTE format('ALTER TABLE public.%I FORCE ROW LEVEL SECURITY', t);
    EXCEPTION WHEN undefined_table THEN
      RAISE NOTICE 'skip missing %', t;
    WHEN OTHERS THEN
      RAISE NOTICE 'FORCE RLS %: %', t, SQLERRM;
    END;
  END LOOP;
END $$;

-- Dead grants: RLS on, zero policies, anon still has SELECT → revoke
DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT c.relname
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relkind = 'r'
      AND c.relrowsecurity
      AND NOT EXISTS (
        SELECT 1 FROM pg_policies p
        WHERE p.schemaname = 'public' AND p.tablename = c.relname
      )
      AND has_table_privilege('anon', c.oid, 'SELECT')
  LOOP
    BEGIN
      EXECUTE format(
        'REVOKE ALL ON TABLE public.%I FROM anon',
        r.relname
      );
      RAISE NOTICE 'revoked anon on zero-policy %', r.relname;
    EXCEPTION WHEN OTHERS THEN
      RAISE NOTICE 'revoke fail %: %', r.relname, SQLERRM;
    END;
  END LOOP;
END $$;
