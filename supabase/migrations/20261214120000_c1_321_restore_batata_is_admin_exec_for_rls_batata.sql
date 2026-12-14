-- Mission 321 C1 — restore EXECUTE on batata_is_admin for anon + authenticated.
-- Regression from 20261214115000: PUBLIC RLS policies (profiles_admin_select,
-- products_admin_all, …) call batata_is_admin(); without EXECUTE, PostgREST
-- returns 42501 ("permission denied for function batata_is_admin") instead of
-- evaluating the policy to false. Historical contract: missions 270 / 304.
-- Function remains SECURITY DEFINER and returns false for non-admins.

BEGIN;

GRANT EXECUTE ON FUNCTION public.batata_is_admin() TO anon;
GRANT EXECUTE ON FUNCTION public.batata_is_admin() TO authenticated;

COMMIT;
