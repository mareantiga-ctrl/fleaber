# E373 remaining after Mission 321 C1 (honest — updated 2026-12-14 ~12:45 Europe/Lisbon)

- Source CSV inventory: **147** POR_REPARAR rows (unchanged until C3 remap)
- OWNs: **19/19** FIXED_CODE-claimed (≠ PASS FIRME)
- Dinheiro + auth EXECUTE + CORS clusters FIXED_CODE this afternoon; **still not C3-ready**

## Gate

- **NO-GO** · Stripe TEST · DPD OFF · PROD
- **Do not hand to C3** until E373 POR_REPARAR code work exhausted (Owner-deferred exceptions only)
- PASS FIRME still Owner/C3 · `goal_complete=false`

## FIXED_CODE this tip (auth EXECUTE + CORS)

| ID | Proof |
|---|---|
| LM-01376 / LM-01530 / LM-01343 | SECDEF inventory; REVOKE 101 auth EXECUTE (96 triggers + service money/ops); auth 321→220; anon stays 27; `batata_is_admin` kept (`auth_execute_revoke_apply_321.json`) |
| LM-01462 CORS | Shared allowlist; foreign Origin → `https://fleaber.pt` (not `*`); 16 Edges redeployed; live OPTIONS probe (`cors_live_321.json`). Residual `*` only on ops/cron/webhook/harness (non-browser) |

## Prior FIXED_CODE (Dinheiro tip — still holds)

01249 tip · 01052/01350/01235 settle refund · 01057 notes · 01244 probe 404 · 01325 · 01218 QA PIs · 00798 commission · 01556 · 01461 · …

## Owner-deferred / Owner-assist

| ID | Why |
|---|---|
| DPD real labels | DPD OFF / NO-GO |
| LM-01324 orphan pago | Finance heal Owner-assist |
| LM-00683/684/719 expire-resume | Owner Stripe TEST cycle |
| LM-01381 anon JWT | Platform publishable key |
| LM-00798 historical commission rows | once-recorded not rewritten |
| PASS FIRME | Owner/C3 |

## Still open for C1 executable (honest)

### UX / other / needs_triage

- LM-01301 a11y polish
- LM-01421 health/version HOST (if still)
- Filter/legal OWNs — retest Owner
- Remaining needs_triage outside closed clusters (see `E373_LM_CLASSIFICATION_321.json`)

### CORS residual (documented, not client CSRF)

Ops/webhook/cron still hardcode `*` without shared helper: `stripe-webhook*`, `notify-dispatch`, `order-shipping-deadline-tick`, `dpd-*-sync/qa/oauth`, `ops-env-audit`, `livekit-egress-cleanup`, denylisted harness. Not browser user-facing.

## Next C1 executable

1. Sweep remaining needs_triage / FAIL_ATUAL outside closed clusters
2. UX residuals if code-fixable without Owner
3. Keep ZIP/IDS honest — **no C3 handoff**
