-- Mission 268 / D22+C3 — least privilege without breaking legit flows.
-- BATATA: no broad revoke of all batata_*; targeted grants only.

-- C3-F011 / D22: email→uid oracle must not be anon-executable
REVOKE ALL ON FUNCTION public.batata_find_user_id_by_email(text) FROM anon;
REVOKE ALL ON FUNCTION public.batata_find_user_id_by_email(text) FROM public;
GRANT EXECUTE ON FUNCTION public.batata_find_user_id_by_email(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.batata_find_user_id_by_email(text) TO service_role;

-- C3-F012 sample: admin helpers should not be anon-callable
DO $$
DECLARE
  fn text;
BEGIN
  FOREACH fn IN ARRAY ARRAY[
    'batata_is_admin()',
    'batata_is_platform_admin()'
  ]
  LOOP
    BEGIN
      EXECUTE format('REVOKE ALL ON FUNCTION public.%s FROM anon', fn);
      EXECUTE format('REVOKE ALL ON FUNCTION public.%s FROM public', fn);
      EXECUTE format('GRANT EXECUTE ON FUNCTION public.%s TO authenticated', fn);
      EXECUTE format('GRANT EXECUTE ON FUNCTION public.%s TO service_role', fn);
    EXCEPTION WHEN undefined_function THEN
      RAISE NOTICE 'skip missing %', fn;
    END;
  END LOOP;
END $$;

-- D22-P2-004: anon must not DML lives
REVOKE INSERT, UPDATE, DELETE ON TABLE public.lives FROM anon;

-- D22-P1-002: security_invoker on public hub views (PG15+)
DO $$
DECLARE
  v text;
BEGIN
  FOREACH v IN ARRAY ARRAY[
    'hub_live_items_public',
    'hub_lives_discovery_public',
    'hub_lives_public',
    'hub_products_public',
    'hub_profiles_public',
    'profiles_directory_public',
    'reviews_public_ratings',
    'v_seguidores_stats',
    'amazon_catalog_readiness'
  ]
  LOOP
    BEGIN
      EXECUTE format('ALTER VIEW public.%I SET (security_invoker = true)', v);
    EXCEPTION WHEN undefined_table THEN
      RAISE NOTICE 'skip missing view %', v;
    WHEN OTHERS THEN
      RAISE NOTICE 'view % alter failed: %', v, SQLERRM;
    END;
  END LOOP;
END $$;
