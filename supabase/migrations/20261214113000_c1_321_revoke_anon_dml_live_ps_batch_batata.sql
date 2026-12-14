-- Mission 321 C1 — LM-01223 batch 3 (live raffle / PS / logs / handles)
-- Residual anon DML; write paths are authenticated or service_role.

BEGIN;

REVOKE INSERT, UPDATE, DELETE ON TABLE public.app_logs FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.live_item_show_events FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.live_private_messages FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.live_raffle_actions FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.live_raffle_audit_log FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.live_raffle_entries FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.live_raffle_lifetime_grants FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.live_raffle_referral_links FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.live_raffle_referral_visits FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.live_raffle_winners FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.live_raffles FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.live_vendor_studio_logs FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.live_viewers FROM anon;

REVOKE INSERT, UPDATE, DELETE ON TABLE public.ps_ingest_audit FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.ps_panel_events FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.ps_reader_heartbeats FROM anon;

REVOKE INSERT, UPDATE, DELETE ON TABLE public.ref_histories FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.ref_history_audit_log FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.ref_history_merges FROM anon;

REVOKE INSERT, UPDATE, DELETE ON TABLE public.profile_handle_blocklist_words FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.profile_handle_claim_log FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.profile_handle_redirects FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.reserved_handles FROM anon;

REVOKE INSERT, UPDATE, DELETE ON TABLE public.seller_helpers FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.staff_action_logs FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.staff_helper_events FROM anon;

COMMIT;
