# E373 remaining after Mission 321 C1 (honest — updated 2026-12-14 ~12:30 Europe/Lisbon)

- Source CSV inventory: **147** POR_REPARAR rows (unchanged until C3 remap)
- OWNs: **19/19** FIXED_CODE-claimed (≠ PASS FIRME)
- Dinheiro settle/refund/tip cluster largely FIXED_CODE this tip; **still not C3-ready**

## Gate

- **NO-GO** · Stripe TEST · DPD OFF · PROD
- **Do not hand to C3** until E373 POR_REPARAR code work exhausted (Owner-deferred exceptions only)
- PASS FIRME still Owner/C3 · `goal_complete=false`

## FIXED_CODE this Dinheiro tip (proofs in `provas/`)

| ID | Proof |
|---|---|
| LM-01249 tip cap | Edge `create-live-tip-checkout` redeployed PROD via CredMan safe script — min€1 max€250 |
| LM-01052 / LM-01350 / LM-01235 | CPI `refundSettleAmountMismatch` before fail-closed throw; redeployed PROD |
| LM-01344 / LM-01239 | CPI logger `stripe_event_id` live on PROD (same CPI deploy) |
| LM-01057 notes forgeable | PIP returns `forged_or_stale_checkout_tag` + sanitize strips tags (`pip_forge_ro_321.json`) |
| LM-01244 secret probe | HTTP 404 GET/POST; deploy denylist (`secret_probe_404_321.json`) |
| LM-01325 payment_processing | Now `0` open attempts (`dinheiro_cluster2_321.json`) |
| LM-01218 anomalous ledger | Residual = QA seed `pi_qa*` / `pi_test_*` only; no real Stripe cancelado-paid orphans |
| LM-00798 commission vs protection | Liquidate prefers `attempt.protection_fee_cents` (`commission_liquidate_apply_321.json`) — historical rows keep once-recorded amount |
| (+ prior) | 01556, 01461, 01353/354, 01377, 01221(=01324 Owner), 01234, underpay €1, anon revoke, …

## Owner-deferred / Owner-assist

| ID | Why |
|---|---|
| DPD real labels / RT-F-A4-297-010 | DPD OFF / NO-GO |
| LM-01324 orphan pago `710f89da-…` | Finance heal Owner-assist (1 historical) |
| LM-00683/684/719 expire-resume | Owner Stripe TEST cancel→expire→resume cycle (code path exists) |
| LM-01381 long-lived anon JWT | Platform publishable key |
| LM-00798 historical commission drift | Already-recorded commissions not rewritten (idempotent once); new liquidations use checkout fee |
| PASS FIRME package | Owner/C3 |

## Still open for C1 executable (honest)

### Segurança residual

- LM-01376 inventory 434 SECDEF — risk-rank revoke beyond anon (auth surface)
- LM-01530 / LM-01343 authenticated EXECUTE broad
- LM-01462 CORS `*`
- LM-01555 raffle sync — seller gate already (FIXED_CODE prior)

### UX / other

- LM-01301 a11y polish
- LM-01421 health/version HOST (if still)
- Filter/legal OWNs — retest Owner
- Remaining needs_triage outside Dinheiro settle cluster

## Classification snapshot

- Dinheiro settle/refund/tip cluster: **FIXED_CODE** (≠ PASS FIRME)
- CSV E373 still shows POR_REPARAR until C3 remap
- owner_assist_retest: expire-resume + finance orphan + historical commission

## Next C1 executable

1. Auth EXECUTE risk-rank (01376 / 01530 / 01343)
2. CORS 01462 if still open
3. Sweep remaining needs_triage outside Dinheiro
4. Keep ZIP/IDS honest — **no C3 handoff**
