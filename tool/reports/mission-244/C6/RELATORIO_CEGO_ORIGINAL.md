# RELATÓRIO CEGO ORIGINAL — Missão 243 C6

**Congelado em:** 2026-11-12T15:50:00Z (aprox.)  
**Fase:** CEGA — sem leitura de conclusões/ZIPs 239–242 nem relatórios de outros auditores.  
**Baseline:** código local + PROD `bpmpkzwnrbmuqnhgdscf` pós migrações `20261112093300`–`93600`; APK `1.0.0+2047`; Hub 237 (sem versão posterior comprovada).  
**Método:** inspeção de código + probes REST/Edge/Postgres não destrutivos (sem pagamento real, sem Stripe LIVE, DPD OFF).  
**Contas QA:** seller `ee7dbdb2-…` · buyer H1132 `05641842-…`.

---

## Veredicto cego (pré-histórico)

A superfície financeira/ACL herdada de rondas anteriores está **maioritariamente fechada** em runtime (reconcile anon, Connect comprador, DPD get_label, underprice catalog, elevação `user_type`, admin RPCs).  

**Nova falha crítica confirmada em PROD:** o quote de portes aceita `p_delivery.shipping_modality=hand` (ou `dpd_service=hand`) mesmo com método de envio transportadora, devolvendo **0 cêntimos**; `checkout_begin` grava `shipping_cents=0` e a encomenda fica com modalidade DPD (`shop_to_shop`) e portes cobrados a 0. Impacto: DPD/grátis para o comprador se o PaymentIntent seguir o total do attempt.

Falhas residuais P2/P3: force-hand RPC sem snapshot; enum GoTrue recover; guest bearer revoke; seller PATCH PII entrega pré-snapshot; spoof `chats.last_message`.

---

## Matriz resumida (cego)

| ID | Título | Class. | Sev | Prova |
|----|--------|--------|-----|-------|
| C243-F-001 | Anon `batata_live_reconcile_stripe_order` oracle | PASS | — | `prod_hunt_243_blind.json` HTTP 401 uniforme |
| C243-F-002 | `batata_set_order_delivery_hand` buyer força hand/€0 se snapshot null | FAIL | P2 | buyer `ok:true` em ordem própria |
| C243-F-003 | Anon SELECT orders | PASS | — | sem linhas |
| C243-F-004 | Buyer SELECT foreign order | PASS | — | |
| C243-F-005 | Buyer UPDATE foreign money cols | PASS | — | |
| C243-F-006 | GoTrue recover enum (exists≠missing) | FAIL | P2 | exists 500 / missing 200 |
| C243-F-007 | Buyer Connect/payout | PASS | — | `seller_only` 403 |
| C243-F-008 | Buyer DPD get_label | PASS | — | 403 forbidden |
| C243-F-009 | Anon reconcile-pending/stale | PASS | — | 401 |
| C243-F-010 | stripe-webhook sem assinatura | PASS | — | missing_signature |
| C243-F-011 | consumer_withdrawal vs money trigger | PASS | — | requested OK |
| C243-F-012 | checkout_begin underprice unit_cents | PASS | — | items=catalog |
| C243-F-013 | Buyer `batata_admin_*` | PASS | — | not_admin / Acesso negado |
| C243-F-014 | Force hand pós begin carrier | PARTIAL | — | begin `invalid_shipping_method` (método curto) |
| C243-F-015 | Buyer refund-order foreign | PASS | — | Sem permissão |
| C243-F-016 | tip-checkout live ended | PASS | — | rejeitado |
| C243-F-017 | Buyer list order_proofs seller prefix | PASS | — | n=0 |
| C243-F-018 | Self PATCH `user_type=admin` | PASS | — | permanece comprador |
| C243-F-019 | Quote 0€ via modality/dpd_service=hand sob método DPD | FAIL | **P0** | 299→0 |
| C243-F-020 | begin grava shipping_cents=0 + order DPD modality | FAIL | **P0** | attempt+order |
| C243-F-021 | Multi-line stamp portes N× | PARTIAL | — | begin all_unavailable |
| C243-F-022 | Seller qty durante hold | PARTIAL | — | begin falhou |
| C243-F-023 | Profiles PII list (1.ª leitura) | FAIL→reclass | — | falso positivo |
| C243-F-023b | Profiles: só telefone próprio | PASS | — | foreign_with_phone=0 |
| C243-F-024 | Guest create→revoke bearer | FAIL | P2 | revoke ok; resolve guest_revoked |
| C243-F-025 | anonymize/finalize foreign | PASS | — | permission denied |
| C243-F-026 | Seller PATCH delivery_phone pré-snapshot | FAIL | P2 | mutated |
| C243-F-027 | PATCH chats.last_message spoof | FAIL | P3 | «cancelamento aceite» |
| C243-F-028 | Hub anon PII cols | PASS | — | |
| C243-F-029 | auth-recover evil redirect | PASS* | — | *código: allowlist omite evil; runtime uniforme |

\*F-029: edge devolve sempre `ok` genérico; inspeção de `auth-recover/index.ts` confirma que `redirect_to` maligno **não** é reencaminhado para GoTrue. Classificação cega final: **PASS** (redirect). O enum GoTrue directo (F-006) permanece FAIL.

---

## Achados detalhados (novos / confirmados cegos)

### C243-F-019 / C243-F-020 — Portes DPD a 0€ via `p_delivery` (P0)

**Causa:** `batata_commerce_quote_shipping_cents` (mig `91200`) resolve modalidade a partir de `p_delivery.shipping_modality` **ou** `p_delivery.dpd_service`. Se valor ∈ {hand,mao,mão} devolve 0 **antes** de validar o método de envio transportadora. `checkout_begin` (`91100`) usa esse quote e sela a encomenda; o helper de seal (93300) pode gravar modalidade DPD a partir do ponto/ref mesmo com `shipping_cents=0`.

**Impacto:** Comprador autenticado inicia checkout com `p_shipping_method="Envio Transportadora (DPD)"` + `p_delivery.shipping_modality="hand"` → attempt `shipping_cents=0`, order `shipping_method` DPD + `shipping_modality=shop_to_shop` + `shipping_cents_charged=0`. Se CPI/Stripe cobrarem `att.total_cents`, Fleaber/seller absorve portes reais.

**Evidência PROD:**
- Quote: método DPD + shop_to_shop → **299**; + hand → **0**.
- Begin ok; attempt `items_cents=1500`, `shipping_cents=0`, `total_cents=1640`; order `9554629d-…` com DPD modality e portes 0.
- Ficheiro: `PROVAS/prod_hunt_243c_freeship.json`.

**Reprodução segura:**
1. Auth buyer QA.
2. `POST /rest/v1/rpc/batata_commerce_quote_shipping_cents` com método DPD e deliveries shop_to_shop vs hand — comparar.
3. `POST …/batata_commerce_checkout_begin` com delivery hand sob método DPD — inspeccionar attempt/orders.
4. Abandonar attempt (`payment_abandoned`) / cancelar ordem — **não pagar**.

### C243-F-002 — `batata_set_order_delivery_hand` (P2)

Buyer em ordem própria com `delivery_snapshot_at` null recebe `ok:true` e força hand/€0. Seller recebe `forbidden`. Sem gate de status/`amount_paid` equivalente ao setter de pickup. Prova: `prod_hunt_243_blind.json`.

### C243-F-006 — Enumeração GoTrue recover (P2)

`POST /auth/v1/recover` com email existente → HTTP **500**; inexistente → **200**. Edge `auth-recover` mascara com mensagem uniforme (bom), mas o endpoint GoTrue directo (anon key) ainda enumera. Prova: `prod_hunt_243_blind.json`.

### C243-F-024 — Guest token revoke (P2)

Qualquer anon com o `guest_token` (bearer secret) pode `batata_commerce_guest_session_revoke`. Design esperado se o token for secreto; risco se XSS/log leakage. Prova: `prod_hunt_243d_idor.json`.

### C243-F-026 — Seller altera telefone de entrega pré-snapshot (P2)

Seller JWT `PATCH orders.delivery_phone` em ordem cancelada/pré-snapshot → 204 e valor alterado. Guard de money não congela delivery sem snapshot/pago. Prova: `prod_hunt_243d_idor.json` (revertido).

### C243-F-027 — Spoof preview chat (P3)

Participante `PATCH chats.last_message='cancelamento aceite'` → aceite. Sem claim monetário directo; engenharia social na inbox. Prova: `prod_hunt_243d_idor.json` (revertido).

---

## Domínios PASS relevantes (cego)

- RLS orders SELECT/UPDATE money cross-user.
- Admin RPCs com grant authenticated mas gate `batata_is_admin` / forbidden.
- Stripe webhook assinatura; reconcile Edge anon 401.
- Refund foreign; tip em live ended; Connect/payout seller_only; DPD label buyer forbidden.
- Catalog underprice no begin; `user_type` self-elevation; anonymize EXECUTE negado; Hub discovery sem cols PII.
- Profiles: SELECT cross-user com cols sensíveis → 400; list só devolve telefone próprio (F-023b).

---

## Bloqueios / não testado (cego)

| ID | Nota |
|----|------|
| C243-F-021 | Multi-SKU begin `all_unavailable` — stock QA |
| C243-F-022 | Begin hand falhou no momento do hold probe |
| C243-NT-01 | Pagamento Stripe real / CPI charge path end-to-end — **não** executado (regra dinheiro) |
| C243-NT-02 | DPD comercial API — OFF |
| C243-NT-03 | Refunds/payouts LIVE — OFF |
| C243-NT-04 | Subagentes explore iniciais (RLS/Stripe/IDOR wave-1) — limites de modelo; wave-2 código+IDOR concluída |

---

## Subagentes (cego)

| Domínio | Resultado usado |
|---------|-----------------|
| Money SECURITY DEFINER / quote | C243-CODE-001/002 → confirmado runtime F-019/020 |
| IDOR/ACL | C243-IDOR-001..008 → F-024/026/027 confirmados; profiles falso positivo corrigido |
| Wave-1 RLS/Stripe/IDOR | limitados; reexecutados localmente via scripts |

Relatórios em `SUBAGENTES/`.

---

## Congelamento

Este documento e `MATRIZ_FALHAS.csv` constituem a **foto cega**. Comparação histórica 239–242 / 220 / 234 ocorre **depois** deste freeze.
