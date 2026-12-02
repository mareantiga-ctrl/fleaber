-- Mission 270 — hub_lives_discovery_public still 401: missing EXECUTE on
-- batata_normalize_handle (and related safe slug helpers) for anon under
-- security_barrier evaluation. Grant only pure/helpers used by public views.

begin;

do $$
declare
  r record;
begin
  for r in
    select p.proname, pg_get_function_identity_arguments(p.oid) as args
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname in (
        'batata_normalize_handle',
        'batata_profile_discovery_slug',
        'batata_product_hub_sellable',
        'batata_profile_is_hub_published',
        'batata_live_is_broadcasting'
      )
  loop
    execute format(
      'grant execute on function public.%I(%s) to anon, authenticated, service_role',
      r.proname,
      r.args
    );
  end loop;
end $$;

notify pgrst, 'reload schema';

commit;
