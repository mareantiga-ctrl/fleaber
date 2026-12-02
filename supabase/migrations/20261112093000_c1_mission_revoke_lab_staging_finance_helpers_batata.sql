-- C1: restore service_only on lab/staging/finance/mirror helpers;
-- drop anon on seller-app helpers that Flutter calls authenticated.
-- Reversible via GRANT.

begin;

-- Lab wipe (was service_only; CREATE OR REPLACE reopened client EXECUTE)
revoke all on function public.batata_lab_clear_all_fm_pending()
  from public, anon, authenticated;
grant execute on function public.batata_lab_clear_all_fm_pending()
  to service_role;

revoke all on function public.batata_lab_clear_fm_pending(uuid)
  from public, anon, authenticated;
grant execute on function public.batata_lab_clear_fm_pending(uuid)
  to service_role;

-- Staging seed / hub test mutators (never client in PROD)
revoke all on function public.batata_staging_h_v1_ux_demo_seed(uuid, uuid)
  from public, anon, authenticated;
grant execute on function public.batata_staging_h_v1_ux_demo_seed(uuid, uuid)
  to service_role;

revoke all on function public.batata_staging_set_fleahub_test_state(uuid, text, boolean, text)
  from public, anon, authenticated;
grant execute on function public.batata_staging_set_fleahub_test_state(uuid, text, boolean, text)
  to service_role;

-- Finance ledger helpers (wallet/commission) — Edge/DEFINER only
revoke all on function public.batata_record_fleaber_commission_once(uuid, numeric, text, text)
  from public, anon, authenticated;
grant execute on function public.batata_record_fleaber_commission_once(uuid, numeric, text, text)
  to service_role;

revoke all on function public.batata_record_buyer_purchase_ledger(uuid)
  from public, anon, authenticated;
grant execute on function public.batata_record_buyer_purchase_ledger(uuid)
  to service_role;

-- Facebook chat mirror — service_only by design
revoke all on function public.batata_live_mirror_facebook_chat(uuid, text, text)
  from public, anon, authenticated;
grant execute on function public.batata_live_mirror_facebook_chat(uuid, text, text)
  to service_role;

-- Bundle expiry: anon could expire ALL pending when p_bundle_id null
revoke all on function public.batata_bundle_touch_expiry(uuid)
  from public, anon;
grant execute on function public.batata_bundle_touch_expiry(uuid)
  to authenticated, service_role;

-- Internal raffle/stock helpers still anon — keep authenticated for seller app paths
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
        'batata_live_raffle_sync_product_qty',
        'batata_raffle_seal_prize_stock',
        'batata_qualify_live_raffle_referral_visits',
        'batata_live_reservation_accept_available',
        'batata_recompact_reservation_queue',
        'batata_recompute_live_item_status'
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
