# A4 — Matrix FAIL / PARTIAL / BLOCKED — executable fixes vs evidence (310.1)

**Rule:** This table does **not** change C3 official states. Placar stays **927 / 814 / 51 / 45 / 16**.  
**C1 ≠ C3 PASS.** Items marked *executable* = unblocked for **C3 scheduling**, not auto-PASS.

Disk source: `docs/cobertura-fleaber/data/MATRIZ_MESTRA_FLEABER.csv` · counts FAIL=51 · PARTIAL=45 · BLOCKED=16.

---

## A. Environment-coherence pack (20 suspended from 309/310) — now schedulable

After A3: both phones **3101** + Hub **310.1-C1** on PROD. Prior freeze reason (App/Hub on TEST) **cleared for scheduling**.

| ID | Prior state (locus) | Executable fix now? | Evidence / gate | Notes for C3 |
|---|---|---|---|---|
| `F-A3-303-HUB-PRODUCT-NOT-FOUND-ANON` | Worklist FAIL_CONFIRMADO | **YES** — retest Hub guest product on PROD | Hub 310.1-C1 live | Was false causality on TEST |
| `RT-D01-0201-HAP-0009` | Matrix PASS_ATUAL | **Revalidate** (not demote) | Dual 3101 | Login/ficha on PROD |
| `RT-D14-0402-HAP-0454` | PASS_PROVISORIO | **Revalidate** | Hub live | |
| `RT-D14-0403-HAP-0456` | PARTIAL | **YES** retest | Hub live | Keep PARTIAL until C3 |
| `TIPS-RIFA-E2E` | Worklist · **#60** | **NO — do not run** | — | Human #60 still suspended |
| `GAP-A4-2972-RAFFLE-01` | BLOCKED | **Schedulable after Master** (not #60 auto) | Devices+Hub PROD | Keep BLOCKED until C3 |
| `RT-A3-299-TIPS-RAFFLE` | BLOCKED | Same | | No #60 |
| `RT-A3-2972-GAP-PUSH-TIPS-RAFFLE` | BLOCKED | Same | | No #60 |
| `F-A4-301-003` | Worklist FAIL | **YES** stock titular on PROD | PROD gate | |
| `F-A4-301-004` | Worklist FAIL | **YES** | PROD gate | |
| `RT-F-A4-297-001` | FAIL_ATUAL | **YES** | Matrix FAIL | |
| `STRIPE-RETURN-AUTH-CHAT` | Worklist | **YES** Stripe TEST inside PROD | A2 Stripe TEST API restored | |
| `RT-A2-297-002-STRIPE-SUCCESS-404` | FAIL_ATUAL | **YES** | Payments return | |
| `RT-SUCCESS-URL` | FAIL_ATUAL | **YES** | | |
| `RT-C3-297-002-CHECKOUT-RETURN-CT` | FAIL_ATUAL | **YES** | | |
| `F-A4-301-009` | Worklist FAIL | **YES** | Wallet/edge | Holds 128.45/14.15 still under_review — payout paths careful |
| `IBAN-CONNECT-TEST` | Worklist | **YES** (Connect TEST) | | |
| `RT-A2-2973-CONNECT-SYNC-AFTER-ONBOARD` | FAIL_ATUAL | **YES** | | |
| `RT-A3-2972-GAP-WALLET-WITHDRAW` | PARTIAL | **Partial** — withdraw blocked while QA under_review | A2 holds prova | Do not clear holds for test convenience |
| `RT-A2-2973-TIP-STRIPE-PAY` | BLOCKED | **Schedulable after Master**; **not #60** | | |

---

## B. Broader FAIL/PARTIAL/BLOCKED (112 rows) — triage classes

| Class | Approx | Executable after 310.1? | Fix vs evidence |
|---|---:|---|---|
| Env/base mismatch historical | subset of 20 above | **Yes (schedule)** | Devices+Hub PROD proofs (A3/A4) |
| Stripe return / Connect / wallet UI | ~8–12 FAIL/PARTIAL | **Yes under Stripe TEST** | A2 TEST API + PROD BD; no LIVE |
| Disputes HAP (`RT-D09-050*`) | PARTIAL | **No clean sample** | 0 disputes in BD — needs Stripe dispute event; not invented |
| Envio/receção/feedback clean sample | PARTIAL | **Limited** | Quarantine/shipped_at history; DPD commercial OFF |
| Tips/raffle BLOCKED | 3+ | **Master gate; no #60** | |
| SSL owner ADIADO `RT-A4-2954-001-…` | 1 | **Owner only** | Unchanged |
| All other FAIL/PARTIAL/BLOCKED | remainder | Case-by-case C3 | Full list export: `_a4_scratch/matrix_fail_partial_blocked.csv` (in pack) |

**Mission 310.1 closed 0 matrix lines.** C3 owns state transitions after independent probe.

---

## C. Non-matrix OPEN (ops)

| Item | State | Owner |
|---|---|---|
| Suspend Supabase TEST project `fxdkn…` | Eval SAFE; **awaiting owner ack** | Owner |
| QA wallets 128.45 / 14.15 `under_review` | Kept | Master / A2 |
| Stripe TEST orphan PIs sum 205.70 | Documented; no mass refund | Master policy |
| Merge A1 tip into long-lived product branch | Required for permanent source tip | C1 |
| Hub `manifest.json` 404 | AVISO | A3 follow-up |
