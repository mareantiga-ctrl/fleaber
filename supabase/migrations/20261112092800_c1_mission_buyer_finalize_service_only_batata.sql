-- C1: batata_buyer_finalize_checkout + may_create were designed service_role-only
-- (OPEN 2026-09-07). CREATE OR REPLACE later reopened anon/authenticated EXECUTE → IDOR.
-- Edge create-payment-intent is the sole caller.

begin;

revoke all on function public.batata_buyer_finalize_checkout(uuid, text, uuid[])
  from public, anon, authenticated;
grant execute on function public.batata_buyer_finalize_checkout(uuid, text, uuid[])
  to service_role;

revoke all on function public.batata_buyer_may_create_session(uuid, text)
  from public, anon, authenticated;
grant execute on function public.batata_buyer_may_create_session(uuid, text)
  to service_role;

-- Related bag claim helpers that take p_buyer_id without JWT binding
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
        'batata_bag_checkout_claim',
        'batata_claim_checkout_session_slot',
        'batata_checkout_mutex_release'
      )
  loop
    execute format(
      'revoke all on function public.%I(%s) from public, anon, authenticated',
      r.proname, r.args
    );
    execute format(
      'grant execute on function public.%I(%s) to service_role',
      r.proname, r.args
    );
  end loop;
end $$;

commit;
