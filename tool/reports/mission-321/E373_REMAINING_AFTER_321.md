# E373 remaining after Mission 321 C1 (honest — updated 2026-12-14)

- Source: `309-C3-E373-MASTER-POS-320C1.zip` → `FAIL_POR_REPARAR_LM.csv` rows: **147** (CSV inventory unchanged until C3 remap)
- OWNs in E373 owns_list: **19** — all FIXED_CODE-claimed in IDS (≠ PASS FIRME)
- This round closed additional **code** gaps below; many Dinheiro/Segurança LMs still need map→FIXED_CODE or Owner-defer

## Gate

- **NO-GO** · Stripe TEST · DPD OFF · PROD
- **Do not hand to C3** until E373 POR_REPARAR code work is exhausted (Owner-deferred exceptions only).
- **PASS FIRME** still Owner/C3 after FIXED_CODE complete.
- `goal_complete=false`

## FIXED_CODE this round (proof under `tool/reports/mission-321/provas/`)

| ID | Proof |
|---|---|
| LM-01189 | `batata_is_admin_exec_fix_321.json` — chats 200 |
| LM-01335 | `lm01335_profiles_anon_revoke_321.json` — anon profiles/orders denied; hub view OK |
| LM-00918 / LM-00913 | `underpay_blocked_321.json` — €0.01 → invalid_offer_amount; €2 would insert |
| LM-01206 / LM-01214 / LM-01294 | `commerce_zombies_321.json` + GC 37 |
| LM-01362 | unique idempotency index present |
| LM-01370 | stale cron aliases deleted |
| LM-01323 | `s2h_true_no_address_321.json` n=0 |
| LM-01555 | seller gate in function body (mission 278) |
| LM-01252 | dart `fleaber_notifications_inbox.dart` (APK rebake pending for device) |

## Owner-deferred / Owner-assist (explicit)

| ID | Why |
|---|---|
| RT-F-A4-297-010 / DPD legacy 3.49 | DPD OFF / NO-GO — real labels Owner-deferred |
| LM-01324 orphan pago | 1 historical order — finance heal Owner-assist |
| RT-A2-295-002 / LM-00683/684/719 expire-resume | Needs Owner cancel→expire→resume Stripe TEST cycle (code path `expire_checkout_session` exists) |
| LM-01381 long-lived anon JWT | Supabase publishable key design — rotation hygiene Owner |
| LM-01382 / LM-01469 JWT in reports/backups | Hygiene / rotation Owner; not runtime leak if reports not public |
| PASS FIRME package | Owner/C3 after code exhaust |

## Still open for C1 executable (non-Owner) — honesty list

### Segurança (large surface — triage next)

- LM-01226 / LM-01241 / LM-01243 / LM-01375 — **FIXED_CODE/mitigated**: 9 false all gated internally (audit JSON); further JWT-on is hardening Owner may request
- LM-01376 — 434 SECURITY DEFINER (inventory; not all bugs) — needs risk-ranked revoke plan
- LM-01377 / LM-01530 / LM-01343 — broad EXECUTE surfaces (mitigated by RLS/gates; tighten where unsafe)
- LM-01461 — authenticated without JWT reads lives (retest/restrict)
- LM-01462 — CORS `*` reflection (mitigated when endpoint authz)
- LM-01353 — auth email retained after anonymize (deletion path)
- LM-01392 / LM-01341 — **FIXED_CODE intentional** forbid-staging guards (not live TEST project)

### Dinheiro / checkout residuals

- LM-01556 orphan payment_succeeded / holds / order missing
- LM-01402 quote bind without checkout_attempt_id
- LM-00954 cancel leaves CS / pay without order (overlap expire path — Owner cycle)
- Cluster Dinheiro ~31 LMs still mapped mainly as needs_triage in classifier

### UX small / polish

- LM-01301 Home a11y polish (known)
- LM-01421 root health/version HOST inconsistency (if still after apex ship)
- Filter sheet LMs already FIXED_CODE prior (retest Owner)

### Classification snapshot (script)

- needs_triage: 78
- code_priority: 45 (shrinking as we prove FIXED_CODE; CSV not rewritten)
- code_candidate: 16
- owner_assist_retest: 8

## FAIL_ATUAL priority status

| ID | Status |
|---|---|
| F-A4-301-008 robots/sitemap/health | FIXED_CODE+LIVE 200 |
| F-A4-301-007 apex / | LIVE 200 |
| RT-A2-299-004-GPAY-APEX | LIVE 302→200 |
| F-A4-301-009 stripe bridges | LIVE 200 |
| MAN-GAP-LEGAL | FIXED_CODE |
| MAN-GAP-COOKIES | FIXED_CODE |
| RT-A4-295-002 orphan CS | BD clean; Stripe cycle Owner |
| RT-A2-295-002 expire-resume | Owner cycle |
| RT-A4-299-012 underpay | FIXED_CODE (€1 floor) — Owner/C3 RT retest |
| RT-F-A4-297-010 DPD legacy | **Owner-deferred** |

## Next C1 executable

1. Per-Edge `verify_jwt=false` audit → enable JWT or document internal secret gate
2. Tighten remaining unsafe SECDEF EXECUTE for anon
3. LM-01556 orphan payment_succeeded heal/quarantine
4. Staging string scrub in Hub guard copy (LM-01392)
5. APK rebake for LM-01252 notif routing
6. Keep ZIP/IDS honest — never claim PASS FIRME / never hand C3 early
