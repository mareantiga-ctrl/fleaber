-- C1 mission · P0-D2-234-001
-- staging_nuke_user_data must NEVER be callable by anon/authenticated/PUBLIC in PROD.
-- Keep EXECUTE for service_role (and postgres owner) only. Reversible: re-GRANT if needed for staging QA allowlist Edge.

begin;

revoke all on function public.staging_nuke_user_data(uuid)
  from public, anon, authenticated;

grant execute on function public.staging_nuke_user_data(uuid)
  to service_role;

-- Sibling staging helpers of the same class (wipe / seed) — harden grants if present.
do $$
declare
  r record;
begin
  for r in
    select p.oid::regprocedure as sig
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname in (
        'staging_nuke_user_data',
        'staging_restore_stock_before_nuke',
        'staging_reset_user_data',
        'staging_wipe_user',
        'qa_nuke_user_data'
      )
  loop
    execute format('revoke all on function %s from public, anon, authenticated', r.sig);
    execute format('grant execute on function %s to service_role', r.sig);
  end loop;
end $$;

commit;
