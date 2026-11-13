# Veredito

## NO-GO

Motivo: pelo menos **dois P1 CONFIRMADOS** em produção após baseline 244/244.1/244.2:

1. **F001** — defesas de URL de storage em PROD só confiam no projecto **staging** → fluxo de disputas/provas/chat quebrado ou perigoso.  
2. **F004** — holds zombi fazem `batata_product_held_qty` overcontar stock dentro da TTL → risco comercial directo.

Adicionalmente há P2 de publicação Hub (paths 404 vs claim 244.2), bundle com staging, dualismo DPD e higiene ops/expire.

**STOP** para Stripe LIVE, DPD comercial e GO de lançamento até C1 corrigir F001+F004 com provas de reteste.
