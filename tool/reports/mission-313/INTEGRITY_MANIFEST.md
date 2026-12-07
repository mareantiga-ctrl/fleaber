# INTEGRITY_MANIFEST — Missão 313

**Momento:** pré-merge A1 ER-001 (após A2 #52 em master)  
**Data (UTC):** 2026-12-07  
**Autor:** A1 (cloud) — manifesto partilhado; baseline A2 preservado

## Baseline

| Campo | Valor |
|---|---|
| Missão anterior | 312 E02 / E81 |
| Baseline commit (missão) | `39649a5` (pós-#51) |
| Master tip ao rebase A1 | `45a6a26` (merge #52 A2 Hub settings + CP) |
| Baseline APK / Hub | APK **3121** / Hub **312-C1-E02** — bake 313 A3 após merge ER-001 |

## Git

| Campo | Valor |
|---|---|
| Branch A1 | `cursor/a1-313-block-user-postgres-9e06` |
| Commit A1 tip | (set at merge) |
| Branch A2 (merged #52) | `cursor/a2-313-hub-settings-postal-dcdd` → `45a6a26` |
| Confirma tip #51 lineage? | **sim** |
| Untracked relevantes | `tool/reports/mission-313/A1/**` ER-001 tech tests |
| Ignored com risco | n/a |

## Builds

| Artefacto | Versão / stamp | SHA256 | Notas |
|---|---|---|---|
| Código A2 | `pt_postal`, conta Hub, `pt-postal-resolve` | via #52 | FIXED_AWAITING_C3 |
| Código A1 | `lib/utils/fleaber_user_moderation.dart` | via #53 | ER-001 ignoreDuplicates |
| APK | — | — | A3 bake after #53 merge |
| Hub | — | — | A3 publish after #53 merge |

## Backend

| Item | Valor |
|---|---|
| Migrações aplicadas nesta missão | nenhuma (A1+A2 client/edge code) |
| Edge | `pt-postal-resolve` repo updated; **PROD redeploy PENDING** (Windows/CredMan) |
| Drift guard | n/a (not stripe-webhook / refund / connect) |
| ER-001 grants | **no UPDATE** on `user_blocks` (intentional) |

## Flags

Stripe TEST · DPD comercial OFF · ship_by OFF · NO-GO

## Matriz

- ER-002 / ER-003 client → #52 FIXED_AWAITING_C3
- ER-001 Bloquear Postgres → #53 FIXED_AWAITING_C3 after merge (≠ C3 PASS)
- ER-004 photo → OWNER_GATED

## Findings abertos

- PROD Edge `pt-postal-resolve` redeploy até locality lista normalizar no edge
- ER-001 App+Hub independent retest (Master-gated C3)
- Photo-on-publish = OWNER_GATED (não imposto)

## Backups recuperáveis

- Store: `/cursor/stores/bc-47b8254e-9f7b-4a54-85ce-95e69626312c/`
- Prior 312 manifests: `tool/reports/mission-312/INTEGRITY_MANIFEST.md`
- Prior ZIP lineage: 312-C1-E02
