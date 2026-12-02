-- A2-308 / conjuntos claim: batata_bag_checkout_claim e SECURITY DEFINER, sem verificacao de dono
-- (so recebe order_ids + token) e estava EXECUTAVEL por 'authenticated': qualquer utilizador
-- autenticado conseguia gravar stripe_checkout_session_id (ex. 'cs_fake...') em encomendas de outro
-- comprador -> envenenar o checkout/reuso de sessao (griefing/DoS; sem movimento de dinheiro).
-- Unico chamador legitimo: Edge create-payment-intent com cliente service_role (supabaseAdmin).
-- A app Flutter nao chama este RPC. Irmaos (finalize/claim_slot/mutex_release/mark_purchased) ja sao service-only.
-- Mantem: postgres + service_role. Sem alterar o corpo da funcao.

REVOKE ALL ON FUNCTION public.batata_bag_checkout_claim(uuid[], text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.batata_bag_checkout_claim(uuid[], text) FROM anon, authenticated;
GRANT EXECUTE ON FUNCTION public.batata_bag_checkout_claim(uuid[], text) TO service_role;
