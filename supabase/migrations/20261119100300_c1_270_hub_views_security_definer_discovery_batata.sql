-- Mission 270 / 269-CRIT-DISCOVERY-401 (part 2)
-- After granting hub helpers to anon, REST returned 200 but 0 rows.
-- Cause: hub_* views use security_invoker=true; profiles RLS only allows
--   admin OR id=auth.uid() → anon cannot see hub_published rows → joins empty.
-- Mission 253 intentionally set security_invoker=false on public discovery views
-- so the view owner (postgres) reads filtered public columns without opening
-- base-table SELECT to anon. Restore that for discovery surfaces only.
-- Keep security_barrier=true. Do NOT widen profiles RLS to anon.

begin;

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
      select 1
      from pg_class c
      join pg_namespace n on n.oid = c.relnamespace
      where n.nspname = 'public'
        and c.relname = v
        and c.relkind = 'v'
    ) then
      execute format(
        'alter view public.%I set (security_barrier = true, security_invoker = false)',
        v
      );
    end if;
  end loop;
end $$;

-- Ensure SELECT grants remain for guests
grant select on public.hub_profiles_public to anon, authenticated;
grant select on public.hub_products_public to anon, authenticated;
grant select on public.hub_lives_discovery_public to anon, authenticated;
grant select on public.hub_live_items_discovery_public to anon, authenticated;

notify pgrst, 'reload schema';

commit;
