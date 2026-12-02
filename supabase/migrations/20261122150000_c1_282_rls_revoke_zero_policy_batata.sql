-- Mission 282 / F-A1-281-002
-- RLS on + 0 policies + GRANT authenticated = landmine.
-- Revoke client privileges; keep service_role. FORCE RLS where owner bypass matters.
-- BATATA: no DROP of tables; no policy that opens SELECT.

BEGIN;

-- 7 tables with auth SELECT grant + zero policies (inventory 282)
REVOKE ALL ON TABLE public.batata_facebook_id_map FROM anon, authenticated;
REVOKE ALL ON TABLE public.batata_private_object_revoked FROM anon, authenticated;
REVOKE ALL ON TABLE public.batata_rpc_rate_limits FROM anon, authenticated;
REVOKE ALL ON TABLE public.commerce_checkout_attempts FROM anon, authenticated;
REVOKE ALL ON TABLE public.commerce_checkout_holds FROM anon, authenticated;
REVOKE ALL ON TABLE public.fleaber_pt_holidays FROM anon, authenticated;
REVOKE ALL ON TABLE public.signup_denied_email_domains FROM anon, authenticated;

GRANT ALL ON TABLE public.batata_facebook_id_map TO service_role;
GRANT ALL ON TABLE public.batata_private_object_revoked TO service_role;
GRANT ALL ON TABLE public.batata_rpc_rate_limits TO service_role;
GRANT ALL ON TABLE public.commerce_checkout_attempts TO service_role;
GRANT ALL ON TABLE public.commerce_checkout_holds TO service_role;
GRANT ALL ON TABLE public.fleaber_pt_holidays TO service_role;
GRANT ALL ON TABLE public.signup_denied_email_domains TO service_role;

-- Defense-in-depth: FORCE RLS on checkout money tables
ALTER TABLE public.commerce_checkout_attempts FORCE ROW LEVEL SECURITY;
ALTER TABLE public.commerce_checkout_holds FORCE ROW LEVEL SECURITY;
ALTER TABLE public.batata_rpc_rate_limits FORCE ROW LEVEL SECURITY;
ALTER TABLE public.batata_facebook_id_map FORCE ROW LEVEL SECURITY;

COMMENT ON TABLE public.commerce_checkout_attempts IS
  '282: client GRANTs revoked; FORCE RLS; service_role / SECDEF only.';

COMMIT;
