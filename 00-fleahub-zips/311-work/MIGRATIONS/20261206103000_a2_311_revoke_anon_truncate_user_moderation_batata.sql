-- A2 Mission 311 fecho definitivo
-- C3: anon retained TRUNCATE (and TRIGGER/REFERENCES) on user_blocks / user_reports
-- because those tables were created AFTER the bulk client-role TRUNCATE revoke
-- (20261112090300). Defense in depth: also strip the same from authenticated;
-- keep intentional DML grants from C1-302 (authenticated SELECT/INSERT[/DELETE]).

BEGIN;

REVOKE TRUNCATE, TRIGGER, REFERENCES ON TABLE public.user_blocks
  FROM anon, authenticated;

REVOKE TRUNCATE, TRIGGER, REFERENCES ON TABLE public.user_reports
  FROM anon, authenticated;

-- Reaffirm intended client DML (idempotent; does not re-grant TRUNCATE).
GRANT SELECT, INSERT, DELETE ON TABLE public.user_blocks TO authenticated;
GRANT SELECT, INSERT ON TABLE public.user_reports TO authenticated;

-- service_role keeps full access for admin / edge paths.
GRANT ALL ON TABLE public.user_blocks TO service_role;
GRANT ALL ON TABLE public.user_reports TO service_role;

COMMIT;
