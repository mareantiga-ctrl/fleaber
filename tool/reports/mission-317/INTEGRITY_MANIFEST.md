# INTEGRITY_MANIFEST — Missão 317

**Momento:** início (Stripe G9 slice — code PR; no bake)  
**Data (Europe/Lisbon):** 2026-12-10  
**Autor:** C1 cloud — Stripe return structural repair

## Baseline

| Campo | Valor |
|---|---|
| Missão anterior | 316-C1-E02 tip / E94 pack |
| Baseline commit | `7f9d43a` (`origin/master`) |
| Baseline APK / Hub | 3160 / 316-C1-E01 (no reinstall this slice) |

## Git

| Campo | Valor |
|---|---|
| Branch | `cursor/mission-317-stripe-return-2e95` |
| Commit efectivo | (tip after this commit) |
| Confirma tip `7f9d43a`? | sim — branched from latest `origin/master` |
| `git status` resumido | G9 Stripe return structural (App deep-link allowlist, tip≡CPI, apex no Hub soft-fallback, settle-before-UI) |
| Untracked relevantes | none intended |

## Builds

| Artefacto | Versão / stamp | SHA256 | Notas |
|---|---|---|---|
| `create-payment-intent/index.ts` (pre-commit tree) | | `2c1c2e86d4d73f0bb23b91a35939d7d8360f737ff3fc666157b6c2e2993c19f8` | Content-Type HTML harden |
| `create-live-tip-checkout/index.ts` | | `39987abd943a6c50c7a2bde3bbfac48fec819300f1838871374cac6030fa2245` | Align CPI return |
| `fleaber_deep_link_service.dart` | | `f81501712b74e6fcbecd2cef9f86b9420ab5be5842c5948efc71f03dc138fc3c` | `.pt+.com+.app` |
| `deploy/fleaber_pt/stripe-success/index.html` | | `66f8164e896d74649b184fa852e811b6f603c0f86000811825bcda2dd6a0c2f0` | no 800ms Hub fallback |
| APK | — | — | **No bake** |
| Hub | — | — | **No bake** |

## Backend

| Item | Valor |
|---|---|
| Migrações aplicadas nesta fatia | nenhuma |
| Edge publicadas | `create-payment-intent` + `create-live-tip-checkout` — **PROD deploy pending** (Windows after merge) |
| Drift guard | do not publish stubs; no stripe-webhook/refund/connect changes |

## Flags

Stripe TEST · DPD comercial OFF · ship_by OFF · **NO-GO** · FIXED ≠ C3 PASS · never Supabase TEST

## Matriz

G9 FIXED_CODE this PR · other E94 RED (stock/conjunto/reviews/Hub…) out of this slice

## Findings abertos

Edge deploy + apex publish on Windows; device matrix App vs Hub; C3 retest — FIXED ≠ C3 PASS

## Backups recuperáveis

Git branch + store `internal/mission-317-stripe-slice.md` + `tool/reports/mission-317/`
