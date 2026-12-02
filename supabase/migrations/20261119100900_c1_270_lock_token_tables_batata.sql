-- Mission 270 / P1-COL-EXPOSE tokens & checkout mutex
-- Remove anon/public client grants on pairing/device token tables.
-- Mutex: service_role only (RLS on, zero policies → deny clients).

begin;

revoke all on table public.ps_pairing_sessions from public, anon;
grant select on table public.ps_pairing_sessions to authenticated;
-- plain device token never needed by PostgREST clients (use SECDEF/Edge)
revoke select (device_token_plain) on table public.ps_pairing_sessions
  from authenticated;
revoke insert, update, delete on table public.ps_pairing_sessions
  from authenticated;
grant all on table public.ps_pairing_sessions to service_role;

revoke all on table public.seller_device_tokens from public, anon;
-- owner select/update of non-secret columns via RLS; hash via service only
grant select, update on table public.seller_device_tokens to authenticated;
revoke select (token_hash) on table public.seller_device_tokens from authenticated;
revoke insert (token_hash) on table public.seller_device_tokens from authenticated;
revoke update (token_hash) on table public.seller_device_tokens from authenticated;
grant all on table public.seller_device_tokens to service_role;

revoke all on table public.batata_checkout_mutex from public, anon, authenticated;
grant all on table public.batata_checkout_mutex to service_role;
alter table public.batata_checkout_mutex enable row level security;
alter table public.batata_checkout_mutex force row level security;

-- stripe payout evidence helper: service only
do $$
declare r record;
begin
  for r in
    select pg_get_function_identity_arguments(p.oid) as args
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='batata_stripe_payout_fail_evidence_ok'
  loop
    execute format(
      'revoke all on function public.batata_stripe_payout_fail_evidence_ok(%s) from public, anon, authenticated',
      r.args
    );
    execute format(
      'grant execute on function public.batata_stripe_payout_fail_evidence_ok(%s) to service_role',
      r.args
    );
  end loop;
end $$;

notify pgrst, 'reload schema';

commit;
