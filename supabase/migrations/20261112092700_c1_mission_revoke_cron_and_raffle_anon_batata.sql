-- C1: cron-like DEFINER jobs must not be anon/JWT callable;
-- raffle seller RPCs drop anon EXECUTE (assert_seller already gates JWT).

begin;

-- Cron / maintenance (service_role / postgres only)
revoke all on function public.batata_expire_product_offers()
  from public, anon, authenticated;
grant execute on function public.batata_expire_product_offers()
  to service_role;

revoke all on function public.batata_generate_auto_feedback(timestamptz)
  from public, anon, authenticated;
grant execute on function public.batata_generate_auto_feedback(timestamptz)
  to service_role;

-- overload without args if present
do $$
begin
  if exists (
    select 1 from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='batata_generate_auto_feedback'
      and pg_get_function_identity_arguments(p.oid) = ''
  ) then
    execute 'revoke all on function public.batata_generate_auto_feedback() from public, anon, authenticated';
    execute 'grant execute on function public.batata_generate_auto_feedback() to service_role';
  end if;
end $$;

revoke all on function public.batata_backfill_handle_suggestions(boolean)
  from public, anon, authenticated;
grant execute on function public.batata_backfill_handle_suggestions(boolean)
  to service_role;

revoke all on function public.batata_close_pending_for_stock(uuid, uuid)
  from public, anon, authenticated;
grant execute on function public.batata_close_pending_for_stock(uuid, uuid)
  to service_role;

-- Raffle: authenticated + service_role (seller assert inside)
do $$
declare
  r record;
begin
  for r in
    select p.oid, p.proname, pg_get_function_identity_arguments(p.oid) as args
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname in (
        'batata_activate_live_raffle',
        'batata_cancel_live_raffle',
        'batata_close_live_raffle',
        'batata_create_live_raffle',
        'batata_draw_live_raffle_winners'
      )
  loop
    execute format(
      'revoke all on function public.%I(%s) from public, anon',
      r.proname, r.args
    );
    execute format(
      'grant execute on function public.%I(%s) to authenticated, service_role',
      r.proname, r.args
    );
  end loop;
end $$;

commit;
