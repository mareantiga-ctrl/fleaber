-- Mission 280.1 / A1-F03 — revoke anon EXECUTE on SECDEF seller/ops RPCs.
-- Keep intentional anon allowlist (guest, hub public, signup, catalog helpers).
-- BATATA: do not revoke guest/checkout/hub/signup paths.

DO $$
DECLARE
  r record;
  v_names text[] := ARRAY[
    'batata_award_live_raffle_purchase_bonus',
    'batata_change_handle',
    'batata_claim_external_reservations',
    'batata_claim_handle',
    'batata_claim_live_raffle_share_intent',
    'batata_join_live_raffle',
    'batata_live_bag_remove_request',
    'batata_live_bag_update_qty',
    'batata_live_mark_qty_confirm_needed',
    'batata_live_purchase_broadcast',
    'batata_live_system_message',
    'batata_notify_helper_invitation',
    'batata_ps_reader_heartbeat',
    'batata_ref_histories_list',
    'batata_ref_histories_merge',
    'batata_ref_histories_merge_preview',
    'batata_ref_history_close',
    'batata_ref_history_close_preview',
    'batata_ref_history_detail',
    'batata_remove_marketplace_live_item',
    'batata_seller_direct_payment_details',
    'batata_staff_ping_active',
    'batata_sync_live_item_for_order',
    'batata_tick_live_raffle',
    'batata_upsert_live_only_item',
    'batata_upsert_marketplace_live_item',
    'seller_trade_request_leave'
  ];
BEGIN
  FOR r IN
    SELECT p.proname, pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.prosecdef
      AND p.proname = ANY (v_names)
  LOOP
    EXECUTE format(
      'REVOKE ALL ON FUNCTION public.%I(%s) FROM PUBLIC, anon',
      r.proname, r.args
    );
    -- Authenticated + service keep EXECUTE (functions still enforce auth.uid()/seller)
    EXECUTE format(
      'GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated, service_role',
      r.proname, r.args
    );
    RAISE NOTICE '280.1 revoke anon SECDEF %', r.proname;
  END LOOP;
END $$;

-- Viewer ping stays anon-callable (Hub/AO VIVO without login).
-- Re-assert grant if present.
DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT p.proname, pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'batata_live_viewer_ping'
  LOOP
    EXECUTE format(
      'GRANT EXECUTE ON FUNCTION public.%I(%s) TO anon, authenticated, service_role',
      r.proname, r.args
    );
  END LOOP;
END $$;

NOTIFY pgrst, 'reload schema';
