-- Mission 268.1 — revoke anon on guard/trigger batata_* not used by Flutter/Edge clients.
BEGIN;

DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_chat_messages_guard_delete'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_chat_messages_guard_delete', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_chat_messages_guard_delete', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_chat_messages_guard_delete', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_chat_messages_guard_delete', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_chat_messages_guard_delete: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_chat_messages_guard_image_url'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_chat_messages_guard_image_url', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_chat_messages_guard_image_url', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_chat_messages_guard_image_url', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_chat_messages_guard_image_url', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_chat_messages_guard_image_url: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_chat_messages_guard_insert'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_chat_messages_guard_insert', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_chat_messages_guard_insert', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_chat_messages_guard_insert', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_chat_messages_guard_insert', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_chat_messages_guard_insert: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_chat_messages_guard_sender'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_chat_messages_guard_sender', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_chat_messages_guard_sender', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_chat_messages_guard_sender', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_chat_messages_guard_sender', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_chat_messages_guard_sender: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_chat_messages_guard_update'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_chat_messages_guard_update', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_chat_messages_guard_update', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_chat_messages_guard_update', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_chat_messages_guard_update', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_chat_messages_guard_update: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_chats_guard_insert'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_chats_guard_insert', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_chats_guard_insert', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_chats_guard_insert', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_chats_guard_insert', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_chats_guard_insert: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_chats_guard_last_message_server_only'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_chats_guard_last_message_server_only', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_chats_guard_last_message_server_only', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_chats_guard_last_message_server_only', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_chats_guard_last_message_server_only', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_chats_guard_last_message_server_only: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_chats_guard_parties'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_chats_guard_parties', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_chats_guard_parties', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_chats_guard_parties', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_chats_guard_parties', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_chats_guard_parties: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_chats_guard_update'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_chats_guard_update', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_chats_guard_update', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_chats_guard_update', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_chats_guard_update', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_chats_guard_update: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_dpd_weight_band'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_dpd_weight_band', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_dpd_weight_band', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_dpd_weight_band', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_dpd_weight_band', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_dpd_weight_band: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_live_items_guard_active_holds'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_live_items_guard_active_holds', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_live_items_guard_active_holds', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_live_items_guard_active_holds', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_live_items_guard_active_holds', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_live_items_guard_active_holds: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_live_items_guard_authority'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_live_items_guard_authority', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_live_items_guard_authority', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_live_items_guard_authority', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_live_items_guard_authority', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_live_items_guard_authority: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_live_messages_guard_sender_label'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_live_messages_guard_sender_label', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_live_messages_guard_sender_label', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_live_messages_guard_sender_label', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_live_messages_guard_sender_label', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_live_messages_guard_sender_label: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_live_raffle_touch_updated'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_live_raffle_touch_updated', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_live_raffle_touch_updated', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_live_raffle_touch_updated', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_live_raffle_touch_updated', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_live_raffle_touch_updated: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_live_reservation_guard_authority'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_live_reservation_guard_authority', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_live_reservation_guard_authority', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_live_reservation_guard_authority', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_live_reservation_guard_authority', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_live_reservation_guard_authority: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_live_reservation_requests_guard_item_sellable'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_live_reservation_requests_guard_item_sellable', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_live_reservation_requests_guard_item_sellable', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_live_reservation_requests_guard_item_sellable', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_live_reservation_requests_guard_item_sellable', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_live_reservation_requests_guard_item_sellable: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_live_reservation_requests_guard_live_active'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_live_reservation_requests_guard_live_active', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_live_reservation_requests_guard_live_active', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_live_reservation_requests_guard_live_active', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_live_reservation_requests_guard_live_active', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_live_reservation_requests_guard_live_active: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_lrr_guard_cancel_cooldown'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_lrr_guard_cancel_cooldown', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_lrr_guard_cancel_cooldown', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_lrr_guard_cancel_cooldown', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_lrr_guard_cancel_cooldown', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_lrr_guard_cancel_cooldown: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_lrr_guard_idempotency_key'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_lrr_guard_idempotency_key', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_lrr_guard_idempotency_key', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_lrr_guard_idempotency_key', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_lrr_guard_idempotency_key', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_lrr_guard_idempotency_key: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_lrr_guard_notes_client'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_lrr_guard_notes_client', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_lrr_guard_notes_client', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_lrr_guard_notes_client', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_lrr_guard_notes_client', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_lrr_guard_notes_client: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_notify_is_service_role'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_notify_is_service_role', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_notify_is_service_role', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_notify_is_service_role', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_notify_is_service_role', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_notify_is_service_role: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_notify_on_chat_message'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_notify_on_chat_message', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_notify_on_chat_message', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_notify_on_chat_message', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_notify_on_chat_message', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_notify_on_chat_message: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_notify_price_offer'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_notify_price_offer', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_notify_price_offer', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_notify_price_offer', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_notify_price_offer', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_notify_price_offer: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_notify_price_offer_outcome'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_notify_price_offer_outcome', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_notify_price_offer_outcome', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_notify_price_offer_outcome', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_notify_price_offer_outcome', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_notify_price_offer_outcome: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_order_commission_amount'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_order_commission_amount', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_order_commission_amount', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_order_commission_amount', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_order_commission_amount', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_order_commission_amount: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_order_dispute_replies_guard_insert'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_order_dispute_replies_guard_insert', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_order_dispute_replies_guard_insert', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_order_dispute_replies_guard_insert', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_order_dispute_replies_guard_insert', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_order_dispute_replies_guard_insert: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_order_dispute_replies_guard_proof'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_order_dispute_replies_guard_proof', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_order_dispute_replies_guard_proof', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_order_dispute_replies_guard_proof', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_order_dispute_replies_guard_proof', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_order_dispute_replies_guard_proof: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_order_disputes_guard_authority'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_order_disputes_guard_authority', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_order_disputes_guard_authority', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_order_disputes_guard_authority', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_order_disputes_guard_authority', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_order_disputes_guard_authority: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_order_disputes_guard_insert_once'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_order_disputes_guard_insert_once', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_order_disputes_guard_insert_once', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_order_disputes_guard_insert_once', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_order_disputes_guard_insert_once', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_order_disputes_guard_insert_once: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_order_disputes_guard_insert_status'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_order_disputes_guard_insert_status', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_order_disputes_guard_insert_status', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_order_disputes_guard_insert_status', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_order_disputes_guard_insert_status', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_order_disputes_guard_insert_status: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_order_disputes_guard_label_url'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_order_disputes_guard_label_url', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_order_disputes_guard_label_url', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_order_disputes_guard_label_url', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_order_disputes_guard_label_url', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_order_disputes_guard_label_url: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_order_disputes_guard_proof_urls'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_order_disputes_guard_proof_urls', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_order_disputes_guard_proof_urls', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_order_disputes_guard_proof_urls', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_order_disputes_guard_proof_urls', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_order_disputes_guard_proof_urls: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_order_disputes_guard_release_lock'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_order_disputes_guard_release_lock', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_order_disputes_guard_release_lock', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_order_disputes_guard_release_lock', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_order_disputes_guard_release_lock', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_order_disputes_guard_release_lock: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_order_disputes_guard_seller_offer'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_order_disputes_guard_seller_offer', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_order_disputes_guard_seller_offer', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_order_disputes_guard_seller_offer', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_order_disputes_guard_seller_offer', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_order_disputes_guard_seller_offer: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_order_disputes_guard_terminal'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_order_disputes_guard_terminal', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_order_disputes_guard_terminal', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_order_disputes_guard_terminal', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_order_disputes_guard_terminal', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_order_disputes_guard_terminal: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_order_wallet_base_eur'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_order_wallet_base_eur', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_order_wallet_base_eur', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_order_wallet_base_eur', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_order_wallet_base_eur', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_order_wallet_base_eur: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_orders_guard_buyer_attribution'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_orders_guard_buyer_attribution', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_orders_guard_buyer_attribution', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_orders_guard_buyer_attribution', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_orders_guard_buyer_attribution', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_orders_guard_buyer_attribution: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_orders_guard_buyer_cannot_self_accept'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_orders_guard_buyer_cannot_self_accept', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_orders_guard_buyer_cannot_self_accept', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_orders_guard_buyer_cannot_self_accept', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_orders_guard_buyer_cannot_self_accept', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_orders_guard_buyer_cannot_self_accept: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_orders_guard_finance_cols'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_orders_guard_finance_cols', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_orders_guard_finance_cols', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_orders_guard_finance_cols', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_orders_guard_finance_cols', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_orders_guard_finance_cols: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_orders_guard_insert_rate'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_orders_guard_insert_rate', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_orders_guard_insert_rate', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_orders_guard_insert_rate', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_orders_guard_insert_rate', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_orders_guard_insert_rate: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_orders_guard_live_coherence'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_orders_guard_live_coherence', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_orders_guard_live_coherence', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_orders_guard_live_coherence', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_orders_guard_live_coherence', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_orders_guard_live_coherence: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_orders_guard_lrr_capacity'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_orders_guard_lrr_capacity', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_orders_guard_lrr_capacity', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_orders_guard_lrr_capacity', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_orders_guard_lrr_capacity', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_orders_guard_lrr_capacity: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_orders_guard_money_cols'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_orders_guard_money_cols', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_orders_guard_money_cols', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_orders_guard_money_cols', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_orders_guard_money_cols', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_orders_guard_money_cols: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_orders_guard_no_reopen_cancelled'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_orders_guard_no_reopen_cancelled', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_orders_guard_no_reopen_cancelled', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_orders_guard_no_reopen_cancelled', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_orders_guard_no_reopen_cancelled', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_orders_guard_no_reopen_cancelled: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_orders_guard_no_reopen_pago'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_orders_guard_no_reopen_pago', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_orders_guard_no_reopen_pago', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_orders_guard_no_reopen_pago', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_orders_guard_no_reopen_pago', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_orders_guard_no_reopen_pago: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_orders_guard_offer_id_seal'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_orders_guard_offer_id_seal', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_orders_guard_offer_id_seal', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_orders_guard_offer_id_seal', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_orders_guard_offer_id_seal', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_orders_guard_offer_id_seal: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_orders_guard_offer_qty'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_orders_guard_offer_qty', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_orders_guard_offer_qty', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_orders_guard_offer_qty', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_orders_guard_offer_qty', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_orders_guard_offer_qty: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_orders_guard_pago_amount_paid'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_orders_guard_pago_amount_paid', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_orders_guard_pago_amount_paid', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_orders_guard_pago_amount_paid', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_orders_guard_pago_amount_paid', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_orders_guard_pago_amount_paid: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_orders_guard_paid_status'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_orders_guard_paid_status', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_orders_guard_paid_status', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_orders_guard_paid_status', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_orders_guard_paid_status', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_orders_guard_paid_status: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_orders_guard_product_hold_capacity'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_orders_guard_product_hold_capacity', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_orders_guard_product_hold_capacity', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_orders_guard_product_hold_capacity', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_orders_guard_product_hold_capacity', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_orders_guard_product_hold_capacity: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_orders_guard_product_seller'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_orders_guard_product_seller', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_orders_guard_product_seller', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_orders_guard_product_seller', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_orders_guard_product_seller', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_orders_guard_product_seller: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_orders_guard_proof_url'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_orders_guard_proof_url', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_orders_guard_proof_url', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_orders_guard_proof_url', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_orders_guard_proof_url', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_orders_guard_proof_url: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_orders_guard_quantity_authority'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_orders_guard_quantity_authority', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_orders_guard_quantity_authority', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_orders_guard_quantity_authority', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_orders_guard_quantity_authority', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_orders_guard_quantity_authority: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_orders_guard_raffle_prize_authority'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_orders_guard_raffle_prize_authority', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_orders_guard_raffle_prize_authority', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_orders_guard_raffle_prize_authority', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_orders_guard_raffle_prize_authority', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_orders_guard_raffle_prize_authority: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_orders_guard_reservation_expires'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_orders_guard_reservation_expires', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_orders_guard_reservation_expires', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_orders_guard_reservation_expires', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_orders_guard_reservation_expires', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_orders_guard_reservation_expires: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_orders_guard_return_delivered_at'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_orders_guard_return_delivered_at', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_orders_guard_return_delivered_at', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_orders_guard_return_delivered_at', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_orders_guard_return_delivered_at', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_orders_guard_return_delivered_at: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_orders_guard_shipping_seal'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_orders_guard_shipping_seal', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_orders_guard_shipping_seal', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_orders_guard_shipping_seal', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_orders_guard_shipping_seal', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_orders_guard_shipping_seal: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_orders_notify_order_paid'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_orders_notify_order_paid', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_orders_notify_order_paid', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_orders_notify_order_paid', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_orders_notify_order_paid', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_orders_notify_order_paid: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_orders_notify_reservation_created'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_orders_notify_reservation_created', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_orders_notify_reservation_created', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_orders_notify_reservation_created', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_orders_notify_reservation_created', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_orders_notify_reservation_created: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_product_offers_guard_authority'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_product_offers_guard_authority', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_product_offers_guard_authority', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_product_offers_guard_authority', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_product_offers_guard_authority', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_product_offers_guard_authority: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_product_offers_guard_write'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_product_offers_guard_write', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_product_offers_guard_write', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_product_offers_guard_write', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_product_offers_guard_write', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_product_offers_guard_write: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_products_guard_active_bundle'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_products_guard_active_bundle', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_products_guard_active_bundle', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_products_guard_active_bundle', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_products_guard_active_bundle', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_products_guard_active_bundle: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_products_guard_active_holds'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_products_guard_active_holds', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_products_guard_active_holds', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_products_guard_active_holds', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_products_guard_active_holds', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_products_guard_active_holds: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_products_guard_quantity_authority'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_products_guard_quantity_authority', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_products_guard_quantity_authority', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_products_guard_quantity_authority', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_products_guard_quantity_authority', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_products_guard_quantity_authority: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_profiles_guard_user_type'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_profiles_guard_user_type', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_profiles_guard_user_type', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_profiles_guard_user_type', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_profiles_guard_user_type', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_profiles_guard_user_type: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_profiles_guard_validation'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_profiles_guard_validation', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_profiles_guard_validation', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_profiles_guard_validation', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_profiles_guard_validation', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_profiles_guard_validation: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_profiles_guard_verification'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_profiles_guard_verification', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_profiles_guard_verification', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_profiles_guard_verification', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_profiles_guard_verification', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_profiles_guard_verification: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_profiles_handle_guard'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_profiles_handle_guard', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_profiles_handle_guard', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_profiles_handle_guard', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_profiles_handle_guard', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_profiles_handle_guard: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_reviews_guard_delete'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_reviews_guard_delete', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_reviews_guard_delete', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_reviews_guard_delete', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_reviews_guard_delete', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_reviews_guard_delete: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_reviews_guard_insert'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_reviews_guard_insert', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_reviews_guard_insert', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_reviews_guard_insert', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_reviews_guard_insert', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_reviews_guard_insert: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_reviews_guard_update'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_reviews_guard_update', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_reviews_guard_update', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_reviews_guard_update', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_reviews_guard_update', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_reviews_guard_update: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_seller_helpers_guard_helper_update'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_seller_helpers_guard_helper_update', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_seller_helpers_guard_helper_update', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_seller_helpers_guard_helper_update', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_seller_helpers_guard_helper_update', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_seller_helpers_guard_helper_update: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_touch_seller_reservation_settings'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_touch_seller_reservation_settings', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_touch_seller_reservation_settings', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_touch_seller_reservation_settings', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_touch_seller_reservation_settings', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_touch_seller_reservation_settings: %', SQLERRM;
END $$;


DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname = 'batata_touch_wallet_updated_at'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM anon', 'batata_touch_wallet_updated_at', r.args);
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM public', 'batata_touch_wallet_updated_at', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated', 'batata_touch_wallet_updated_at', r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role', 'batata_touch_wallet_updated_at', r.args);
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'skip batata_touch_wallet_updated_at: %', SQLERRM;
END $$;

COMMIT;