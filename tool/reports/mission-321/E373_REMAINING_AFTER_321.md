# E373 remaining after Mission 321 C1 (honest — updated 2026-12-14 ~13:20 Europe/Lisbon)

Source CSV: **147** POR_REPARAR rows (unchanged until C3 remap).

After FIXED_CODE claims + Owner-defer (see `provas/honest_remainder_sweep_321.json`):

| Bucket | Count |
|---|---:|
| FIXED_CODE claimed (LM ids) | **70** |
| **open_c1** (still executable / triage) | **56** |
| owner_defer | **22** |
| owner_assist_retest (PASS reval) | **2** |

**NO-GO · not C3-ready · `goal_complete=false`**

## Owner-defer only (this tip rule)

| ID | Why |
|---|---|
| LM-00683 / 00684 / 00719 | Owner Stripe TEST cancel→expire→resume |
| LM-01381 | Platform publishable anon JWT |
| LM-01324 / 01221 / 01351 | Finance orphan / historical pago — Owner-assist (no C1 money mutate) |
| LM-01565 / 01529 | AASA TEAMID — Owner iOS |
| DPD label/carrier cluster | DPD OFF / NO-GO |

## FIXED_CODE this sweep (checkout / hygiene / host)

| ID | Proof |
|---|---|
| LM-01339 | orders FK → commerce_checkout_attempts live PROD |
| LM-01402 | quote claim requires attempt + CPI Edge belt; CPI redeployed |
| LM-01248 | ops Edges: service key match only (no unsigned role decode) |
| LM-01390 | CORS Allow-Headers hygiene live |
| LM-01469 | lab defines JSON anon JWT redacted |
| LM-01531 / 01388 / 01409 | Caddy sensitiveProbe 404 live (+ `/version` JSON Content-Type) |
| prior UX tip | 01421 / 00899… / 01301 / 01260 / 01355 |

## Bake / deploy debt

- Hub rebake for 01260 on live Hub
- APK rebake for a11y + password + live title
- `refund-order` local ahead/behind PROD — **do not deploy** until 308.2 sync (dead parseJwtRole already unused for auth on PROD path)

## Next C1

1. Continue open_c1 (money residuals that are code, JWT backup archives 01382, grants 01237/01571, guest purge 00699, …)
2. **No C3** until open_c1 exhausted or Owner-deferred
