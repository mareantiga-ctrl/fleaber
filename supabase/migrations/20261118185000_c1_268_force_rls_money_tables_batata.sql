-- Mission 268 / D22-P1-007 (targeted) — FORCE RLS on money tables only.
-- service_role bypasses RLS in Supabase; table owner no longer bypasses.

DO $$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'orders',
    'order_items',
    'wallet_ledger',
    'fleaber_commissions',
    'checkout_attempts',
    'live_bag_shipping_quotes'
  ]
  LOOP
    BEGIN
      EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
      EXECUTE format('ALTER TABLE public.%I FORCE ROW LEVEL SECURITY', t);
      RAISE NOTICE 'FORCE RLS on %', t;
    EXCEPTION WHEN undefined_table THEN
      RAISE NOTICE 'skip missing %', t;
    WHEN OTHERS THEN
      RAISE NOTICE 'FORCE RLS failed on %: %', t, SQLERRM;
    END;
  END LOOP;
END $$;
