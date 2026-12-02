-- C1 mission · M-A-010 / M-A-011 / M-A-013
-- Seal + tip pending + checkout_complete: never client-callable.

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
        'batata_commerce_seal_attempt_orders_shipping',
        'batata_create_live_tip_pending',
        'batata_commerce_checkout_complete'
      )
  loop
    execute format('revoke all on function %s from public, anon, authenticated', r.sig);
    execute format('grant execute on function %s to service_role', r.sig);
  end loop;
end $$;
