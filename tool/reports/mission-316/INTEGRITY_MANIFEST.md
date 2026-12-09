# INTEGRITY_MANIFEST — Missão 316

**Momento:** pré-publicação (code PR; no bake)  
**Data (Europe/Lisbon):** 2026-12-09  
**Autor:** C1 cloud — commerce slice rebased onto #64 tip

## Baseline

| Campo | Valor |
|---|---|
| Missão anterior | 315-C1-E01 |
| Baseline commit | `d625687` (master: #63+#64 merged) / prior product tip `54c5a34` |
| Baseline APK / Hub | 3150 / 315-C1-E01 |

## Git

| Campo | Valor |
|---|---|
| Branch | `cursor/mission-316-commerce-offers-87c8` |
| Commit efectivo | (tip after rebase onto `d625687`) |
| Confirma tip #63+#64? | sim — rebase onto `origin/master` @ `d625687` |
| `git status` resumido | G5/G6/G7/G8/G15 commerce + mig + CPI |
| Untracked relevantes | none after commit |

## Builds

| Artefacto | Versão / stamp | SHA256 | Notas |
|---|---|---|---|
| Código fonte | branch tip | | commerce offers + prior #63/#64 |
| APK | — | — | **No bake** |
| Hub | — | — | **No bake** |

## Backend

| Item | Valor |
|---|---|
| Migrações nesta fatia | `20261209090000_c1_316_cancel_chat_bump_allowlist_batata.sql` (#63) + `20261209120000_a2_316_commerce_offer_g5_g8_g15_batata.sql` (this PR) — **PROD apply pending** (Windows after merge) |
| Edge | `create-payment-intent` tree changes — **PROD deploy pending** (Windows after merge) |
| Drift guard | do not publish stubs |

## Flags

Stripe TEST · DPD comercial OFF · ship_by OFF · **NO-GO** · FIXED ≠ C3 PASS

## Matriz

G5/G6/G7/G8/G15 FIXED_CODE in this PR · G9/G10/G11/G13/G14 via #63 · G1–G4/G12 via #64 · ≠ C3 PASS

## Findings abertos

PROD migration + Edge deploy on Windows; bake APK3160 / Hub 316-C1-E01 later; C3 retest

## Backups recuperáveis

Git branches + `tool/reports/mission-316/`
