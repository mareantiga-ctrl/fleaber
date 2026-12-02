# A4 — Phase 2 integrated review (Mission 310)

**Date:** 2026-12-02 Europe/Lisbon · **Auditor:** A4  
**Inputs:** `A4_INDEPENDENT_PASS.md` (P1) · `A1_REPORT.md` (#12) · `A2_REPORT.md` (#11) · `A3_REPORT.md` (#13)  
**Policy:** **NO-GO** · production-only · matrix no reset · **C1 ≠ C3 PASS** · no #60 human request

---

## Executive verdict

| Question | Answer |
|---|---|
| Are App (seller) + Hub + ops on the **same** authorized PROD (`bpmpkzwnrbmuqnhgdscf`)? | **YES for seller APK 3100 + Hub 310-C1 + CredMan/ops** (A4 re-probed live). Buyer TCL **pending** 3100 install. |
| Is the dart-define binding gap closed in **delivered** artifacts? | **YES for 3100 / Hub live** (prod auth host present; gate + negative 3081 control). Residual staging **string** hits in JS remain — see AVISO. |
| May C1 claim C3 PASS / GO? | **NO.** Independent screen retests not run. Financial OPEN remains. |
| Mission 310 environment restabelecimento? | **TECHNICALLY RESTORED** (with buyer + finance caveats) · **NO-GO comercial** |

---

## Independent A4 probes (Phase 2)

| Probe | Result |
|---|---|
| Live `version.json` | `stamp=310-C1` · `fleaber_build=3100-c1-20261202_183537` · mission 310 |
| Live `main.dart.js` | 7 539 825 B · ASCII `bpmp…` **PROD=5** · `fxdk…` **TEST=2** |
| Seller `JRK7AINR9DIJEQ8P` | `versionCode=3100` · lastUpdate `2026-12-02 18:35:48` Europe/Lisbon |
| Buyer `a698f0de` | **OFFLINE — APK 3100 install still blocked/pending** (A3 retry noted; USB absent). Matches A3 BLOCKED. |
| APK `fleaber-3100-release.apk` SHA256 | `1A80653217018626B73E6DDC72133A39D5EC3907F42F03DFA3914FF8C1FFB6FF` **MATCH** A3 |
| Matrix CSV | **927** · approved **814** · FAIL **51** · PARTIAL **45** · BLOCKED **16** · ADIADO **1** — **unchanged** |

---

## Review of peer corrections

### A1 — env / Stripe / finance — **ACCEPT with OPEN flags**

| Claim | A4 |
|---|---|
| Prod CredMan `bpmp…` | Aligns with P1 + live_ops |
| `supabase.dart` fromEnvironment + refuse silent test when production | Required root fix; A3 baked with it — **ACCEPT as code gate** |
| QA wallets `under_review` (128.45 + 14.15) | **ACCEPT** as temporary payout block; balances unchanged claimed |
| Orphan cron → wallet release SAFE | Aligns with A2 ROLLBACK story — **ACCEPT as dry-run** |
| Order `48fbe3f2` OPEN / do not confirm receipt | **CONFIRMED OPEN** — carry to HANDOFF |
| Stripe TEST API blocked (no CredMan test secret) | Noted tooling gap — not GO blocker alone |

### A2 — stock / cron / logistics — **ACCEPT with ops watch**

| Claim | A4 |
|---|---|
| PROD-only writes via CredMan | Consistent |
| Cron + guest hand schema align (no `updated_at`/`delivered_at`) | Matches 309 finding; applied PROD — **ACCEPT** |
| Idempotency 3→0→0 ROLLBACK | **ACCEPT** as proof method |
| Next `*/15` will conclude 3 orphans permanently | **FLAG** — expected; A1 says no wallet credit; watch still |
| Soft-hold 300 absent | Aligns with P1 constraints — **ACCEPT** |
| Screen/direct PASS | **Not claimed** — correct |

### A3 — APK/Hub delivery — **ACCEPT with buyer pending + residual AVISO**

| Claim | A4 |
|---|---|
| APK 3100 seller install + prod gate | **Reconfirmed** by A4 adb + SHA |
| Hub 310-C1 live stamp + prod auth | **Reconfirmed** version.json + JS PROD hits |
| Buyer install blocked offline | **Reconfirmed** |
| Divergence 3071→3081 documented | Aligns with P1 (hardcoded test + non-binding defines) |
| Negative gate fails 3081 | Credible; not re-run this pass |
| Residual staging literals in live JS | A4 sees TEST=2; A3 prova `testAuth=1` — **AVISO** for C3 (confirm runtime host dial, not only string presence) |

---

## What is still NOT done

1. Buyer TCL `a698f0de` → install APK **3100** when USB returns (**still blocked offline** at FINAL pack time).  
2. Financial reconciliation of `48fbe3f2` — **no receipt confirm**.  
3. Clear QA `under_review` — only after Master go-live decision.  
4. C3 independent screen retests of the **20** suspended controls (now unblocked *for scheduling*, not auto-PASS).  
5. Human **#60** (tips/raffle) — still **do not request**.  
6. Matrix line state changes — **none** this mission (no reset; no C1→PASS).  
7. Commercial GO — **NO-GO**.

---

## Matrix reconcile (no write to CSV)

| Metric | Value | Action 310 |
|---|---:|---|
| Total | 927 | keep |
| Approved | 814 | keep |
| FAIL / PARTIAL / BLOCKED | 51 / 45 / 16 | keep |
| Owner ADIADO | 1 (`RT-A4-2954-001-FLEABER-COM-SSL`) | keep |
| Lines closed as PASS by C1/A4 | **0** | — |
| Proposal 957 | not in matrix | still out |

The **20** environment-divergence suspended retests (309 A4) are documented in `HANDOFF_C3.md`. Their matrix/worklist **states are unchanged**. Eligibility note: seller+Hub now on PROD; buyer still on pre-3100 until install — C3 should prefer post-buyer-3100 for App dual-device flows.

---

## Anti-regression checklist (A4)

- [x] No matrix CSV rewrite  
- [x] No #60  
- [x] No C3 mobilize  
- [x] No receipt confirm `48fbe3f2`  
- [x] NO-GO explicit  
- [x] C1 ≠ C3 PASS explicit  
- [x] Passwords / anon full keys excluded from FINAL zip staging  
- [x] Large APK binary excluded from zip (SHA only)  

---

## Deliverables

- `00-fleahub-zips/310-C1-RESTABELECIMENTO-INTEGRAL-AMBIENTES-FLEABER.zip`  
- sibling `.sha256`  
- `HANDOFF_C3.md` (inside pack + `310-work/`)  
- This review (`A4_PHASE2_INTEGRATED_REVIEW.md`)
