# RELATÓRIO CEGO ORIGINAL — C3-243

**Missão:** Auditoria independente integral pós-C1-242  
**Auditor:** C3  
**Fase:** 1 (cega) — congelado **antes** de consultar 239/240/241/242  
**At freeze:** 2026-11-12T15:47:00Z (aprox.)  
**PROD:** `bpmpkzwnrbmuqnhgdscf`  
**Baseline comprovada:** APK **2047**, Hub **237**, mig fingerprints **93300–93600**, compra mão **13,25 €** Ana Marques order `d896fe22` status `pago` (PI+CS TEST).

## Veredicto cego (pré-histórico)

**NO-GO comercial.** Há falhas P0 novas/abertas sob prova própria; baseline mão/pago OK; stack APK/Hub/mig OK.

## Síntese por subagente

| Sub | Veredicto | P0/P1 críticos sob prova |
|-----|-----------|--------------------------|
| A Segurança | PARTIAL | GoTrue recover enum P2; pairing anon P3; RLS/IDOR/financial deny PASS |
| B Stripe | FAIL | B04 carrier pay PI-null; B08 resume não testado; baseline+mão+refund+bundle-begin PASS |
| C Marketplace | FAIL | C4 conjunto: quote RPC ok / BD cents null / CPI 400; begin mão/carrier/stock PASS |
| D Android/Hub | PARTIAL | 2047/237/home/gravados OK; Encomendas nav FAIL; UX 13,25€ no chat vendedor PASS COM AVISO |
| E Ops | FAIL | cron verify+invokes PASS; refund-order health 404; begin signature 404 pós-revoke; mig PASS COM AVISO |

## Achados cegos (não classificados vs histórico)

| ID | Sev | Resultado | Prova |
|----|-----|-----------|-------|
| BASE-1325 | P0 | PASS | order pago hand + Stripe TEST |
| HAND-BEGIN | P0 | PASS | begin mao dpd_service null |
| B04-CARRIER-PAY | P0 | FAIL | session_payment_intent_null |
| B08-RESUME | P0 | FAIL | depende B04 |
| C4-BUNDLE-PERSIST | P0 | FAIL | cents não persistem; CPI 400 |
| NOTIF-PAID | P1 | FAIL | sem order_paid_* pós-pago |
| E03-REFUND-404 | P1 | FAIL | health 404 (B05 auth PASS) |
| E05-BEGIN-SIG | P1 | FAIL | schema cache signature |
| A-20 GOTRUE | P2 | FAIL | enum 500 vs 200 |
| D05 ENCOMENDAS | P2 | FAIL | lista Comprado buyer NOT_TESTED |

## O que NÃO é falha comprovada

- Ausência de teste Encomendas buyer ≠ falha de produto (prova chat vendedor existe).
- `refund-order` 404 no health probe ≠ refund quebrado (B05 com auth PASS).
- Bundle-begin via `batata_commerce` multi-order (B06 PASS) ≠ fluxo `product_bundles` quote (C4 FAIL) — caminhos distintos.

## Artefactos Fase 1

- `SUBAGENTES/A–E/` RELATORIO + MATRIZ + PROVAS  
- `PROVAS/` baseline  
- `FASE1_CEGA/MATRIZ_FALHAS_DRAFT.csv`  
- `SCRIPTS/`  
- `CHECKPOINTS/`  
- `PEDIDO_HUMANO_JOAO.md`

## Freeze

Este ficheiro + matriz draft + provas subagentes constituem o **congelamento Fase 2**. Qualquer consulta a 239–242 ocorre só depois deste marco.
