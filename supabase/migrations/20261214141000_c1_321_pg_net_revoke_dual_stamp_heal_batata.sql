-- 321-C1 LM-01517 — harden pg_net ACL (no client USAGE/SELECT)
BEGIN;
DO $do$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT quote_ident(n.nspname) || '.' || quote_ident(c.relname) AS fq
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'net' AND c.relkind IN ('r','p','v','m')
  LOOP
    EXECUTE format('REVOKE ALL ON TABLE %s FROM PUBLIC', r.fq);
    EXECUTE format('REVOKE ALL ON TABLE %s FROM anon', r.fq);
    EXECUTE format('REVOKE ALL ON TABLE %s FROM authenticated', r.fq);
  END LOOP;
END
$do$;
REVOKE USAGE ON SCHEMA net FROM PUBLIC, anon, authenticated;
COMMIT;
