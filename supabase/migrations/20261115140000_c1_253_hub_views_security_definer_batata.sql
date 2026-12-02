-- C1 Mission 253 — restore anon FleaHub Explore catalogue.
-- Root cause: 20261112091400 forced security_invoker=true on all hub_% views.
-- Under invoker, anon hits profiles RLS (own-row only) → hub_profiles_public=0
-- → hub_products_public join empty while Android marketplace (products RLS) stays full.
-- Fix: public Hub discovery/catalogue views run as owner (barrier kept) so projected
-- columns stay public without widening profiles RLS (iban/phone stay protected).

alter view public.hub_profiles_public set (security_barrier = true, security_invoker = false);
alter view public.hub_products_public set (security_barrier = true, security_invoker = false);
alter view public.hub_lives_discovery_public set (security_barrier = true, security_invoker = false);
alter view public.hub_lives_public set (security_barrier = true, security_invoker = false);

-- Seller shop / recordings surfaces used by public Hub pages
do $$
begin
  if to_regclass('public.hub_live_items_public') is not null then
    execute 'alter view public.hub_live_items_public set (security_barrier = true, security_invoker = false)';
  end if;
  if to_regclass('public.hub_recordings_public') is not null then
    execute 'alter view public.hub_recordings_public set (security_barrier = true, security_invoker = false)';
  end if;
exception when others then
  raise notice 'optional hub view alter skipped: %', sqlerrm;
end $$;

notify pgrst, 'reload schema';
