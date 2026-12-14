-- Mission 321 C1 — REVOKE EXECUTE on trigger-only functions from client roles.
-- Triggers still fire as table owner; RPC surface must not call these.

BEGIN;

REVOKE ALL ON FUNCTION public.batata_checkout_attempt_delivery_guard() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.batata_holds_stamp_released_on_consume() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.batata_live_raffles_block_new_insert() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.batata_lives_ended_at_guard() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.batata_lives_guard_viewer_count() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.batata_lives_scrub_keys_on_end() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.batata_orders_ensure_status_chat_card() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.batata_orders_guard_dispute_status() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.batata_orders_guard_expiry_reason() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.batata_orders_notify_dpd_phase() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.batata_orders_notify_shipping_cycle() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.batata_orders_post_cancel_chat() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.batata_orders_stamp_dpd_labeled() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.batata_orders_stamp_shipped_at_on_enviado() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.batata_product_offers_ensure_chat_card_tg() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.batata_products_canonicalize_state_trg() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.batata_products_draft_not_listed() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.batata_products_owner_guard() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.batata_products_unlist_when_unavailable() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.batata_profiles_guard_max_listing_photos() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.batata_seller_helpers_force_pending_insert() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.trg_batata_consume_holds_on_order_pago() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.trg_batata_holds_supersede_buyer_product() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.trg_batata_release_holds_on_order_cancel() FROM PUBLIC, anon, authenticated;

-- Admin probe should not be a public RPC either
REVOKE ALL ON FUNCTION public.batata_is_admin() FROM PUBLIC, anon, authenticated;

COMMIT;
