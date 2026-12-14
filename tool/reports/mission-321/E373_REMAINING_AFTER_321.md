# E373 remaining after Mission 321 C1 (honest — updated 2026-12-14 afternoon)

- Source CSV inventory: **147** POR_REPARAR rows (unchanged until C3 remap)
- OWNs: **19/19** FIXED_CODE-claimed (≠ PASS FIRME)
- This round closed more security/dinheiro code gaps; **still not C3-ready**

## Gate

- **NO-GO** · Stripe TEST · DPD OFF · PROD
- **Do not hand to C3** until E373 POR_REPARAR code work exhausted (Owner-deferred exceptions only)
- PASS FIRME still Owner/C3 · `goal_complete=false`

## FIXED_CODE this residual cluster (proofs in `provas/`)

| ID | Proof |
|---|---|
| LM-01556 | `orphan_payment_succeeded_321.json` — 0 orphan / 0 open holds |
| LM-01461 | `lives_anonymize_apply_321.json` — anon lives `*/0`; hub_lives_public OK |
| LM-01353 / 01354 | anonymize scrub + heal; `anonymized_still_real_email=0` |
| LM-01377 / checkout_begin | `checkout_begin_gate_321.json` — anon RPC `identity_required` |
| LM-01344 / 01239 | `stripe_event_ledger_321.json` — webhook unique + checkout_events.stripe_event_id |
| (+ prior round) | 01189, 01335, 00918, 01206/214/294, 01362, 01370, 01323, Edge JWT, 01252 |

## Owner-deferred / Owner-assist

| ID | Why |
|---|---|
| DPD real labels / RT-F-A4-297-010 | DPD OFF / NO-GO |
| LM-01324 orphan pago `710f89da-…` | Finance heal Owner-assist (1 historical) |
| LM-00683/684/719 expire-resume | Owner Stripe TEST cancel→expire→resume cycle (code path exists) |
| LM-01381 long-lived anon JWT | Platform publishable key |
| PASS FIRME package | Owner/C3 |

## Still open for C1 executable (honest)

### Dinheiro (triaged — next code targets)

From classifier (~31 Dinheiro-tagged). Closed this tip: 01556, 01344/01239, 01221(=01324), 01249 (repo), 01234.

Still open:

- LM-01052 quote drift 24h settle throw sem auto-refund
- LM-01057 pagamento-em-curso notes forjáveis
- LM-01218 estados financeiros anómalos ledger
- LM-01235 refund soft-fail / mismatch
- LM-01244 probe substring+prefix Stripe
- LM-01325 payment_processing during audit (transient)
- LM-01350 sec_fase1_settle_amount_mismatch throws without refund
- LM-00798 platform commission vs protection_fee
- **Deploy pending:** `create-live-tip-checkout` tip cap + CPI `stripe_event_id` logger (MCP deploy denied)

### Segurança residual

- LM-01376 inventory 434 SECDEF — risk-rank revoke beyond anon (auth surface)
- LM-01530 / LM-01343 authenticated EXECUTE broad
- LM-01462 CORS `*`
- LM-01555 raffle sync — seller gate already (FIXED_CODE prior)

### UX / other

- LM-01301 a11y polish
- LM-01421 health/version HOST (if still)
- Filter/legal OWNs — retest Owner

## Classification snapshot

- needs_triage: 78 (many Dinheiro now triaged above)
- code_priority: 45 (several FIXED_CODE this tip — CSV not rewritten)
- owner_assist_retest: 8

## Next C1 executable

1. Dinheiro: 01052 / 01350 settle mismatch → auto-refund path
2. 01234 tip secret scan / 01249 tip cap verify
3. 01221 population of pago-without-stripe-ids beyond known orphan
4. Auth EXECUTE risk-rank (01376/01530)
5. Keep ZIP/IDS honest — no C3 handoff
