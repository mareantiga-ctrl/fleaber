# RELATÓRIO CEGO ORIGINAL — Missão 245 C6

**Congelado:** 2026-11-12T19:05Z (aprox.)  
**Baseline:** APK `1.0.0+2048` · Hub **244.2** · PROD pós migs `94400`–`94410`  
**Fase cega:** sem leitura de conclusões/ZIPs 239–244 de auditores.  
**Método:** código + probes REST/Edge/Postgres não destrutivos (sem charge LIVE, DPD OFF).

## Veredicto cego (pré-histórico)

Vários fechos de 243/244 **confirmados em runtime** (free-ship DPD+hand, chat spoof, pairing anon, Connect buyer, reconcile anon, pickup quote).  

**Novas falhas P1 confirmadas em PROD:**
1. **C245-F-012** — Parte JWT reabre encomenda `cancelado_reembolsado` (com `amount_paid_cents>0`) para `reserva_pendente`.
2. **C245-F-013b** — Buyer chama `batata_set_order_delivery_home(p_order_id)` em encomenda **paga** com `delivery_snapshot_at` null → `ok:true`, força `shipping_modality/dpd_service=shop_to_home`.

**P2 novos/residuais:** método `ctt`/`correios` flat 350¢ + begin aceite; seller PATCH delivery PII; GoTrue enum; guest bearer revoke; `fleaber://` redirect allowlist ampla (código).

## Matriz cega (resumo)

| ID | Class. | Sev | Novidade | Título |
|----|--------|-----|----------|--------|
| F-001 | PASS | — | FECHO_243 | DPD+hand modality free-ship |
| F-002 | PASS | — | FECHO_243 | DPD+dpd_service=hand |
| F-003 | FAIL | P2 | NOVA | Quote flat 350 via ctt/correios |
| F-004 | FAIL | P2 | NOVA | begin aceita ctt shipping_cents=350 |
| F-005 | PASS | — | FECHO_244 | set_order_delivery_hand carrier |
| F-006 | FAIL | P2 | HISTORICA_220 | GoTrue recover enum 500/200 |
| F-007 | PARTIAL | P2 | NOVA | auth-recover fleaber:// arbitrary (código) |
| F-008 | PASS | — | FECHO_234 | Buyer Connect seller_only |
| F-009 | PASS | — | FECHO_244 | chat last_message spoof |
| F-010/021 | PASS | — | FECHO_244 | pairing anon |
| F-011 | FAIL | P2 | RESIDUAL_243 | Seller PATCH delivery_phone |
| F-012 | FAIL | **P1** | **NOVA** | reopen cancelado_reembolsado |
| F-012b | PASS | — | — | restore status após probe |
| F-013b | FAIL | **P1** | **NOVA** | home RPC on paid null-snapshot |
| F-013c/c2 | PARTIAL | — | — | pickup signature/probe |
| F-014 | PASS | — | — | profiles PII |
| F-015 | PASS | — | — | wallet refund/release gate |
| F-016 | PASS | — | — | admin list |
| F-017 | FAIL | P2 | RESIDUAL | guest revoke bearer |
| F-018/022 | PASS | — | FECHO_234 | reconcile anon denied |
| F-019 | PASS | — | FECHO_244 | pickup quote 299 |
| F-020 | FAIL | P2 | NOVA | ctt 350 vs DPD bands (1.5kg) |
| F-023 | PARTIAL | — | — | home unpaid begin path |
| F-025 | PASS | — | — | refund foreign |
| F-026 | PASS | — | — | webhook signature |
| F-027 | PASS | — | — | chat_messages IDOR |
| F-028 | PASS | — | — | user_type elevation |

## Achados P1 (detalhe)

### C245-F-012 — Reopen `cancelado_reembolsado` → `reserva_pendente`

- **Causa:** denylist `no_reopen` / guards de status não incluem o novo status `cancelado_reembolsado` (94410).
- **Impacto:** encomenda já reembolsada (paid=1061¢ no fixture QA) volta a estado unpaid reservável → confusão stock/ledger/UI; risco de reprocessamento.
- **Prova:** `PROVAS/prod_hunt_245b_idor.json` — PATCH 204, after=`reserva_pendente`; restore em F-012b.
- **Repro segura:** QA order `cancelado_reembolsado` + JWT parte → PATCH status; reverter imediatamente.

### C245-F-013b — `batata_set_order_delivery_home` pós-pagamento

- **Causa:** RPC só exige `p_order_id`; GUC interno contorna freeze de delivery; denylist não bloqueia `pago` quando snapshot null (assimetria vs hand em 94400).
- **Impacto:** buyer altera modalidade para `shop_to_home` após pagamento sem re-quote de portes.
- **Prova:** `PROVAS/prod_hunt_245d_fix_home.json` — order `a10eae79-…` status pago, paid 1061, `ok:true`.
- **Repro segura:** buyer JWT em order paga QA com snapshot null; não usar contas reais.

## Cobertura / saturação

Novas rondas (C–E) deixaram de revelar P0; P1s estabilizaram. PASS repetidos em admin, profiles, messages, webhook, refund, Connect, reconcile, pairing, quote hand/pickup.

**NOT_TESTED / limites:** expire↔pay TOCTOU real; bundle seal overwrite E2E; CPI legacy S2S default (código); Hub `returnTo` browser; pickup paid com todos os args (PARTIAL); Stripe charge path; DPD comercial.

## Congelamento

Este documento + `MATRIZ_COBERTURA.csv` = foto cega. Comparação histórica **depois**.
