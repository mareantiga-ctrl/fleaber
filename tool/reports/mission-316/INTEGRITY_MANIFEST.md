# INTEGRITY_MANIFEST — Missão 316

**Momento:** pré-publicação (code PR; no bake)  
**Data (UTC):** 2026-12-09  
**Autor:** C1 cloud worker (Stripe/chat/DPD slice FSA-101)

## Baseline

| Campo | Valor |
|---|---|
| Missão anterior | 315 |
| Baseline commit | `70cec4f` |
| Baseline APK / Hub | APK3150 / Hub 315-C1-E01 |

## Git

| Campo | Valor |
|---|---|
| Branch | `cursor/mission-316-stripe-chat-dpd-2533` |
| Commit efectivo | (see tip after push) |
| Confirma tip 315? | sim — branched from `70cec4f` |
| `git status` resumido | focused G9/G10/G11/G13/G14 |
| Untracked relevantes | n/a after commit |
| Ignored com risco | n/a |

## Builds

| Artefacto | Versão / stamp | SHA256 | Notas |
|---|---|---|---|
| Código fonte (paths chave) | branch tip | | CPI Edge; chat; prize copy; seller form; mig cancel bump |
| APK | — | — | **No bake** |
| Hub | — | — | **No bake** |

## Backend

| Item | Valor |
|---|---|
| Migrações aplicadas nesta missão | `20261209090000_c1_316_cancel_chat_bump_allowlist_batata.sql` **in repo; PROD apply pending** (MCP sem `bpmpkzwnrbmuqnhgdscf`) |
| Edge publicadas | `create-payment-intent` **not deployed this slice** — code in PR |
| Drift guard | N/A until Edge publish |

## Flags

Stripe TEST · DPD comercial OFF · ship_by OFF · NO-GO

## Matriz

G9/G10/G11/G13/G14 → FIXED_CODE (see ID_MAP_STRIPE_CHAT_DPD.csv). ≠ C3 PASS.

## Findings abertos

G1–G8, G12, G15 sibling. Edge + mig PROD apply. Device retest after bake.

## Backups recuperáveis

Git branch + `tool/reports/mission-316/`.
