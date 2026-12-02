-- Mission 270 — cycle 3 residual: revoke anon/PUBLIC on seller/staff/PS/live
-- privileged RPCs that still had client EXECUTE after 1008.
-- Authenticated kept only where the app calls with body auth.uid() gates.
-- Withdrawal-refund marker: service_role only (edge/webhook).

begin;

-- P1: authenticated must not call withdrawal-refund marker directly
do $$
declare
  r record;
begin
  for r in
    select pg_get_function_identity_arguments(p.oid) as args
    from pg_proc p
    join pg_namespace ns on ns.oid = p.pronamespace
    where ns.nspname = 'public'
      and p.proname = 'batata_mark_consumer_withdrawal_refunded'
  loop
    execute format(
      'revoke all on function public.batata_mark_consumer_withdrawal_refunded(%s) from public, anon, authenticated',
      r.args
    );
    execute format(
      'grant execute on function public.batata_mark_consumer_withdrawal_refunded(%s) to service_role',
      r.args
    );
  end loop;
end $$;

-- Dangerous seller/staff/PS/live helpers: drop anon/PUBLIC; keep authenticated + service_role
do $$
declare
  r record;
  names text[] := array[
    'batata_confirm_ps_reservation',
    'batata_confirm_ps_reservation_v2',
    'batata_create_seller_device_token',
    'batata_revoke_seller_device_token',
    'batata_live_ref_open_reservations_preview',
    'batata_live_reservation_queue_for_live',
    'batata_live_start_open_reservations_check',
    'batata_process_live_reservation_request',
    'batata_migrate_live_catalog',
    'batata_publish_hub',
    'batata_staff_has_permission',
    'batata_staff_invite_helper_by_email',
    'batata_update_live_item'
  ];
  n text;
begin
  foreach n in array names
  loop
    for r in
      select pg_get_function_identity_arguments(p.oid) as args
      from pg_proc p
      join pg_namespace ns on ns.oid = p.pronamespace
      where ns.nspname = 'public' and p.proname = n
    loop
      execute format(
        'revoke all on function public.%I(%s) from public, anon',
        n,
        r.args
      );
      execute format(
        'grant execute on function public.%I(%s) to authenticated, service_role',
        n,
        r.args
      );
    end loop;
  end loop;
end $$;

-- Ops shared payment intents view: strip silly anon table privs (no SELECT for anon)
revoke all on table public.batata_ops_shared_payment_intents from anon, authenticated;
grant select on table public.batata_ops_shared_payment_intents to service_role;

notify pgrst, 'reload schema';

commit;
