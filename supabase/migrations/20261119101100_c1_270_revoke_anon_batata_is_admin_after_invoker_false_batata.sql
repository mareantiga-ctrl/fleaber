-- Mission 270 follow-up (discovery 401 root-cause report):
-- After 1003 set hub_* security_invoker=false, anon no longer needs
-- EXECUTE on batata_is_admin to evaluate base-table admin policies.
-- 1002 re-granted it as interim fix; revoke anon to restore 268 lockdown.
-- Keep authenticated + service_role. Do not change hub view invoker flags.

begin;

revoke execute on function public.batata_is_admin() from anon, public;

-- Defense: ensure catalogue views remain definer (idempotent with 1003)
do $$
declare
  v text;
begin
  foreach v in array array[
    'hub_profiles_public',
    'hub_profiles_discovery_public',
    'hub_products_public',
    'hub_lives_public',
    'hub_lives_discovery_public',
    'hub_live_items_public',
    'hub_live_items_discovery_public',
    'hub_live_messages_public',
    'hub_reviews_public'
  ]
  loop
    if exists (
      select 1 from pg_class c
      join pg_namespace n on n.oid = c.relnamespace
      where n.nspname = 'public' and c.relname = v and c.relkind = 'v'
    ) then
      execute format(
        'alter view public.%I set (security_barrier = true, security_invoker = false)',
        v
      );
    end if;
  end loop;
end $$;

notify pgrst, 'reload schema';

commit;
