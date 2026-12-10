# INTEGRITY_MANIFEST — Missão 317 (P1 chat/review slice)

**Momento:** início (baseline) + pré-PR code seal  
**Data (UTC):** 2026-12-10T08:12:00Z  
**Autor:** C1 cloud worker (P1 reviews/cancel/chat)

## Baseline

| Campo | Valor |
|---|---|
| Missão anterior | 316 E02 bake |
| Baseline commit | `7f9d43a` (`origin/master`) |
| Baseline APK / Hub | APK **3160** · Hub **316-C1-E01** (E94 gate) |

## Git

| Campo | Valor |
|---|---|
| Branch | `cursor/mission-317-chat-review-rls-80eb` |
| Commit efectivo | `bcf0856` (includes e5f1466 fix) |
| Confirma tip master? | sim — branched from `7f9d43a` |
| `git status` resumido | P1 slice files only |
| Untracked relevantes | report + mig + App edits |
| Ignored com risco | n/a |

## Builds

| Artefacto | Versão / stamp | SHA256 | Notas |
|---|---|---|---|
| Código fonte (paths chave) | mig + chat/cancel/review | (git) | NO bake this worker |
| APK | — | — | **NO phones/bake** per assignment |
| Hub | — | — | not in this slice |

## Backend

| Item | Valor |
|---|---|
| Migrações nesta fatia | `20261210120000_c1_317_seller_review_rls_cancel_bump_batata.sql` (**repo only** — PROD apply via Windows CredMan; MCP cannot see `bpmpkzwnrbmuqnhgdscf`) |
| Edge publicadas | none in this slice |
| Drift guard | n/a (no stripe-webhook / refund-order / create-connect-account) |

## Flags

Stripe TEST · DPD comercial OFF · ship_by OFF · **NO-GO** · **FIXED ≠ C3 PASS**

## Matriz

P1 only: LM-01601 · LM-01600 · LM-01605 · LM-01604. Do **not** reopen G10 LM-01599 (PASS FIRME E94).

## Findings abertos

- PROD apply of new mig not done in this cloud VM (no CredMan / MCP deny on PROD ref).
- UX/BD/RT three-gate PASS deferred to C1 product validation + C3 — FIXED_CODE only here.

## Backups recuperáveis

Git branch + PR; prior 316 migs already on PROD per `mission-316-prod-ops.md`.
