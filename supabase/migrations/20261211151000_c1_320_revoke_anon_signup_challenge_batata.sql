-- Mission 320 / LM-01515 · LM-01516 — harden signup challenge RPCs on PROD.
-- anon EXECUTE allowed unauthenticated challenge mint/verify (E137 probe 200).
-- Client App does not call these RPCs directly (challenge_token via Auth meta);
-- Auth hooks use service_role / definer. Keep authenticated for rare in-app use.

REVOKE ALL ON FUNCTION public.signup_issue_challenge(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.signup_issue_challenge(text) FROM anon;
GRANT EXECUTE ON FUNCTION public.signup_issue_challenge(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.signup_issue_challenge(text) TO service_role;

REVOKE ALL ON FUNCTION public.signup_verify_challenge(uuid, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.signup_verify_challenge(uuid, text) FROM anon;
GRANT EXECUTE ON FUNCTION public.signup_verify_challenge(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.signup_verify_challenge(uuid, text) TO service_role;

COMMENT ON FUNCTION public.signup_issue_challenge(text) IS
  'Mission 320: anon EXECUTE revoked (LM-01515). service_role + authenticated only.';
COMMENT ON FUNCTION public.signup_verify_challenge(uuid, text) IS
  'Mission 320: anon EXECUTE revoked (LM-01516). service_role + authenticated only.';
