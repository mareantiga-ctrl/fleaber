-- Mission 321 C1 / LM-01335 — anon must not SELECT profiles.iban/phone (or any profiles row).
-- Public Hub discovery uses hub_profiles_public (and similar views), not base profiles.
-- Defense-in-depth: REVOKE table SELECT from anon (column grants come from table GRANT).
-- Also scope profiles_admin_select to authenticated so anon no longer evaluates batata_is_admin
-- on profiles (products_admin_all still needs anon EXECUTE on batata_is_admin).

BEGIN;

REVOKE SELECT, REFERENCES, TRIGGER ON TABLE public.profiles FROM anon;

DROP POLICY IF EXISTS profiles_admin_select ON public.profiles;
CREATE POLICY profiles_admin_select
  ON public.profiles
  FOR SELECT
  TO authenticated
  USING (public.batata_is_admin());

-- orders.delivery_phone: anon should not have SELECT on base orders either if present
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM information_schema.role_table_grants
    WHERE table_schema = 'public' AND table_name = 'orders'
      AND grantee = 'anon' AND privilege_type = 'SELECT'
  ) THEN
    REVOKE SELECT, REFERENCES, TRIGGER ON TABLE public.orders FROM anon;
  END IF;
END $$;

COMMIT;
