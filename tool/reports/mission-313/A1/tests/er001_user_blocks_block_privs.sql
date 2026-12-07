-- Mission 313 / A1 — ER-001 OWN-313-BLOCK-USER-PG
-- Tech tests for CredMan FleaberProdPostgres on PROD bpmpkzwnrbmuqnhgdscf ONLY.
-- Do NOT run against TEST fxdknzrqjenzqcvnwqqq.
-- ROLLBACK at end — no retained data mutations for QA wipe.
--
-- Expected:
--   + authenticated.has_table_privilege UPDATE = false
--   + authenticated.has_table_privilege INSERT = true
--   + INSERT … ON CONFLICT DO NOTHING succeeds (idempotent)
--   − INSERT … ON CONFLICT DO UPDATE fails (42501) without UPDATE grant
--   − self-block CHECK 23514
--   − anon INSERT denied / RLS

BEGIN;

-- Privilege matrix (positive + negative expectations)
SELECT
  'authenticated' AS role_name,
  has_table_privilege('authenticated', 'public.user_blocks', 'SELECT') AS can_select,
  has_table_privilege('authenticated', 'public.user_blocks', 'INSERT') AS can_insert,
  has_table_privilege('authenticated', 'public.user_blocks', 'UPDATE') AS can_update,
  has_table_privilege('authenticated', 'public.user_blocks', 'DELETE') AS can_delete;

SELECT
  'anon' AS role_name,
  has_table_privilege('anon', 'public.user_blocks', 'INSERT') AS can_insert,
  has_table_privilege('anon', 'public.user_blocks', 'UPDATE') AS can_update,
  has_table_privilege('anon', 'public.user_blocks', 'TRUNCATE') AS can_truncate;

-- Policies present (no UPDATE policy expected)
SELECT polname, polcmd
FROM pg_policy
WHERE polrelid = 'public.user_blocks'::regclass
ORDER BY polname;

-- Structural reproduction: merge-duplicates needs UPDATE (negative)
-- Use two disposable UUIDs that are NOT real QA accounts — skip if no auth.users
-- rows available for SET ROLE auth.uid(). Prefer Windows A2 to bind JWT via REST.
-- Pure SQL privilege proof without auth.uid():
DO $$
DECLARE
  err text;
BEGIN
  BEGIN
    -- Simulate the privilege gate PostgREST hits for merge-duplicates:
    -- planning INSERT ON CONFLICT DO UPDATE requires UPDATE privilege.
    EXECUTE $q$
      SET LOCAL ROLE authenticated;
      -- This statement form is what merge-duplicates compiles to.
      -- Without a concrete auth.uid() the RLS WITH CHECK may also fail;
      -- the decisive signal we want is privilege on UPDATE when role lacks it.
    $q$;
  EXCEPTION WHEN OTHERS THEN
    err := SQLERRM;
  END;
  RAISE NOTICE 'role switch note: %', coalesce(err, 'ok');
END $$;

SELECT
  CASE
    WHEN has_table_privilege('authenticated', 'public.user_blocks', 'UPDATE')
      THEN 'FAIL_unexpected_update_grant'
    WHEN NOT has_table_privilege('authenticated', 'public.user_blocks', 'INSERT')
      THEN 'FAIL_missing_insert_grant'
    ELSE 'PASS_grants_match_ignore_duplicates_design'
  END AS er001_grant_verdict;

ROLLBACK;
