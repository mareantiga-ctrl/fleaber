-- Mission 270 / 269-CRIT-DISCOVERY-401
-- Hub public views use security_invoker=true. Underlying RLS on lives calls
-- batata_profile_is_hub_published(); views also call batata_profile_discovery_slug /
-- batata_product_hub_sellable. Those helpers had EXECUTE only for authenticated →
-- anon REST returned HTTP 401 while UI showed empty marketplace.
-- Grant EXECUTE on safe boolean/slug SECDEF helpers to anon (no PII beyond hub_published).

begin;

grant execute on function public.batata_profile_is_hub_published(uuid)
  to anon, authenticated, service_role;

-- discovery slug + sellable used inside hub_* views under invoker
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
        'batata_profile_discovery_slug',
        'batata_product_hub_sellable'
      )
  loop
    execute format(
      'grant execute on function public.%I(%s) to anon, authenticated, service_role',
      r.proname,
      r.args
    );
  end loop;
end $$;

-- batata_is_admin: used in products_admin_all policy; anon must be able to *evaluate*
-- the policy expression (returns false for non-admins). Without EXECUTE → 401 on SELECT.
grant execute on function public.batata_is_admin()
  to anon, authenticated, service_role;

notify pgrst, 'reload schema';

commit;
