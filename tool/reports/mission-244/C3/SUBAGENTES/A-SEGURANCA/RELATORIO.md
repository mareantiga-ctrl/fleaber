# RELATÓRIO — SUBAGENTE A (Segurança / Auth / RLS) — C3-243

**At:** 2026-11-12T15:44:00+00:00  
**Project:** `bpmpkzwnrbmuqnhgdscf` (PROD)  
**Modo:** auditoria CEGA (sem 239–242). PROD read-only + probes JWT não destrutivos.  
**Veredicto:** **PARTIAL** — críticos P0 PASS; residual GoTrue P2 + pairing anon P3.

## Matriz (síntese)

| ID | Área | Resultado | Sev |
|----|------|-----------|-----|
| A-01..A-08 | RLS/IDOR orders/profiles/products | **PASS** | P0 |
| A-09..A-14 | Financial RPC JWT deny | **PASS** | P0 |
| A-15..A-16 | Nuke / TRUNCATE | **PASS** | P0/P1 |
| A-17 | Pairing claim service_role only | **PASS** | P0 |
| A-18 | `batata_ps_create_pairing` EXECUTE anon | **PARTIAL** | P3 |
| A-19 | Edge auth-recover anti-enum | **PASS** | P1 |
| A-20 | GoTrue `/auth/v1/recover` enum 500 vs 200 | **FAIL** | P2 |
| A-21..A-22 | GUC money immutability | **PASS** | P0/P1 |
| A-23 | Legit quote+begin mão buyer | **PASS** | P0 |

## Achados

1. **P2 FAIL A-20** — GoTrue recover: email existente → HTTP 500 (SMTP); inexistente → HTTP 200 `{}`. Enumeração residual (Edge recover mascarado OK em A-19).
2. **P3 PARTIAL A-18** — anon tem EXECUTE em `batata_ps_create_pairing`; runtime soft-deny `not_authenticated`.

## Provas

`PROVAS/00_summary.json`, `01_*`…`09b_*`, `MATRIZ.csv`.

## Limitações

Sem exploração ofensiva além de IDOR REST e JWT deny. Sem alterar políticas RLS.
