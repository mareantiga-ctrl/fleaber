-- Mission 321 C1 — LM-01223 batch 2 (commerce / wallet / reservations)
-- Write policies are authenticated/party-scoped; anon DML grants are residual.
-- Keep SELECT where marketplace/public reads need it; REVOKE writes.

BEGIN;

-- Commerce / offers / bundles
REVOKE INSERT, UPDATE, DELETE ON TABLE public.product_offers FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.product_bundles FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.seller_bundle_discounts FROM anon;

-- Stock / reservas
REVOKE INSERT, UPDATE, DELETE ON TABLE public.live_reservation_requests FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.live_items FROM anon;

-- Social marketplace (auth-only policies)
REVOKE INSERT, UPDATE, DELETE ON TABLE public.favorites FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.follows FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.reviews FROM anon;

-- Disputes / notifications
REVOKE INSERT, UPDATE, DELETE ON TABLE public.order_disputes FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.order_dispute_replies FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.user_notifications FROM anon;

-- Money surfaces (FORCE RLS already; strip excess grants)
REVOKE INSERT, UPDATE, DELETE ON TABLE public.wallets FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.wallet_transactions FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.wallet_payout_ledger FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.stripe_checkout_events FROM anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.live_tips FROM anon;

-- Profiles: signup uses authenticated after auth.users insert; strip anon DML
REVOKE INSERT, UPDATE, DELETE ON TABLE public.profiles FROM anon;

COMMIT;
