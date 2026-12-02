# A4 — Phase 2 integrated review (Mission 310.1)

**Date:** 2026-12-02 Europe/Lisbon · **Auditor:** A4  
**Inputs:** `A4_INDEPENDENT_PASS.md` (P1) · `A1_REPORT.md` (#16) · `A2_REPORT.md` (#15) · `A3_REPORT.md` (#17)  
**Policy:** **NO-GO** · production-only Supabase · matrix **no reset / no C3 official state edits** · **C1 ≠ C3 PASS** · **no #60**

---

## Executive verdict

| Question | Answer |
|---|---|
| Are App (both phones) + Hub + ops on authorized PROD `bpmp…`? | **YES** — seller+buyer **3101**, Hub **310.1-C1**, CredMan/ops PROD (A4 re-probe) |
| Is silent TEST fallback blocked for delivery builds? | **YES on baked tip `3c3c99e`** (A1 gate + A3 bake). Product tip merge still C1 follow-up. |
| Is Supabase TEST project fully suspended? | **NO** — A1 evaluated SAFE_TO_PAUSE_AFTER_OWNER_ACK; **awaits owner**. Active project still exists. |
| May C1 claim C3 PASS / commercial GO? | **NO.** Independent screen retests not run. Holds remain. **NO-GO.** |
| Mission 310.1 TEST-block close? | **TECHNICALLY CLOSED for delivery surfaces** (with residual AVISOs) · **NO-GO comercial** |

---

## Independent A4 probes (Phase 2)

| Probe | Result |
|---|---|
| Live `version.json` | stamp **310.1-C1** · `fleaber_build=3101-c1-20261202_192622` · mission 310.1 |
| Live `main.dart.js` | **7 540 549** B · SHA256 `5E1FD22A…CCBF2` **MATCH** A3 · ASCII **PROD=8** · **TEST=6** (gate/staging-ref residue — AVISO) |
| Seller `JRK7AINR9DIJEQ8P` | `versionCode=3101` · lastUpdate `2026-12-02 19:21:56` Europe/Lisbon |
| Buyer `a698f0de` | `versionCode=3101` · lastUpdate `2026-12-02 19:22:07` Europe/Lisbon |
| APK 3101 SHA256 | `824B7BCC…6814` (A3) — devices claim match |
| CLI `supabase/.temp/project-ref` (A1 tree) | **`bpmp…`** |
| `tool/live_ops_staging.env` | **QUARANTINED stub** (no TEST URL/service_role) |
| Matrix CSV | **927** · approved **814** · FAIL **51** · PARTIAL **45** · BLOCKED **16** · ADIADO **1** — **unchanged** |
| Main `deploy/fleaber_pt` Hub JS | Still **stale** 7 678 303 B ≠ live — do not use as published (A3 stage SHA matches live) |

---

## Review of peer corrections

### A1 — TEST isolation — **ACCEPT with OPEN (suspend awaits owner)**

| Claim | A4 |
|---|---|
| Fail-closed `supabase.dart` on mergeable tip | **ACCEPT** as code gate; baked by A3 at `3c3c99e` |
| staging.env quarantine + CLI→PROD | **Reconfirmed** on disk |
| NEG1–2/4–5 | Credible unit/ops proofs — **ACCEPT** |
| NEG3/6/7 handoff A3 | **Closed by A3** (A4 re-probe devices+Hub) |
| Stripe TEST CredMan kept | **ACCEPT** — Stripe TEST ≠ Supabase TEST |
| Suspend TEST project | **OPEN — owner ack required** (not executed) |
| README/deploy TEST recipes purged | Claimed — **ACCEPT with AVISO** historical migrations still mention `fxdkn…` (docs/history only) |

### A2 — financial close — **ACCEPT with holds + residual Stripe orphans**

| Claim | A4 |
|---|---|
| PROD CredMan before writes | Consistent |
| Stripe TEST API restored | Aligns with CredMan presence; RO only claimed |
| Holds 128.45 + 14.15 `under_review` | **ACCEPT** keep |
| 37.50 / 52.98 release refuses | **ACCEPT** as no fake money |
| 205.70 Stripe orphan PIs documented, no BD invent | **ACCEPT** — still OPEN at Stripe TEST (no mass refund) |
| `48fbe3f2` → `cancelado_reembolsado` via official finalize, **no confirm receipt** | **ACCEPT** from prova JSON (status flip + refund id + ledger processed) — closes prior Mission 310 OPEN |
| Sister `0dd0e95e` | Same path — **ACCEPT** |
| Cron real 0→0→0 after Oct orphans concluded | **ACCEPT** idempotency story |
| Screen PASS | Not claimed — correct |

### A3 — devices + Hub — **ACCEPT with residual TEST string AVISO**

| Claim | A4 |
|---|---|
| Bake from A1 tip `3c3c99e` | **ACCEPT** |
| Both phones **3101** | **Reconfirmed** adb |
| Hub 310.1-C1 live + JS SHA | **Reconfirmed** |
| NEG3/6/7 PASS | **ACCEPT** + A4 live corroboration |
| Runtime PROD proofs | Buyer auth health 200 + seller ping claimed; A4 confirms Hub+devices stamps |
| `manifest.json` 404 | **AVISO** non-blocking |
| Main deploy tree stale | **AVISO** — use A3 stage / live only |

---

## Phase 1 bypass map — disposition

| # | Bypass | Disposition after 310.1 |
|---|---|---|
| B1 | Base source hardcoded TEST | **Mitigated** on A1 tip + A3 bake; **C1 must merge** tip into product line |
| B2 | Debug default TEST | Intentional for non-prod; release/product refuse — **ACCEPT** |
| B3 | Orphan env policy | Documented alignment — residual drift **AVISO** |
| B4 | staging.env+service_role | **Quarantined** |
| B5 | CredMan Stripe TEST | **Kept by design** (PROD Stripe-TEST) |
| B6 | CLI project-ref TEST | **Retargeted PROD** |
| B7 | Tooling corpus | Partially gated; historical scripts remain — **AVISO** |
| B8 | Edge README TEST deploy | **Replaced** (A1) |
| B9 | Staging deploy lane | Still opt-in flag — **ACCEPT** |
| B10 | Local Hub ≠ live | A3 stage matches live; **main deploy still stale** |
| B11 | Buyer 3001 | **Closed** — buyer 3101 |
| B12 | Inventory noise | Noted |

---

## Fails sent back (owners)

| Owner | Item | Severity |
|---|---|---|
| **Owner** | Pause/suspend Supabase TEST `fxdkn…` after ack | OPEN |
| **C1** | Merge A1 tip into product delivery line; pack FINAL; no C3 PASS claim | Required |
| **A3 follow-up** | Optional Hub `manifest.json` static ensure; refresh main `deploy/fleaber_pt` or quarantine | AVISO |
| **A2/Master** | Clear QA `under_review` only after go-live recon; 205.70 Stripe orphans policy | Watch |
| **A4→C3** | Do not auto-PASS the 20 suspended screen retests / matrix FAIL|PARTIAL|BLOCKED | See fails table |

---

## Matrix reconcile (no CSV write)

| Metric | Value | Action 310.1 |
|---|---:|---|
| Total | 927 | keep |
| Approved | 814 | keep |
| FAIL / PARTIAL / BLOCKED | 51 / 45 / 16 | keep |
| Owner ADIADO | 1 | keep |
| Lines closed as PASS by C1/A4 | **0** | — |

See `A4_MATRIX_EXECUTABLE_FAILS_TABLE.md` — executable **retest eligibility** only; **C1 ≠ C3 PASS**.

---

## Anti-regression checklist

- [x] No matrix CSV rewrite  
- [x] No #60  
- [x] No C3 mobilize  
- [x] No artificial confirm receipt  
- [x] NO-GO explicit  
- [x] C1 ≠ C3 PASS explicit  
- [x] APK binary excluded from FINAL zip (SHA only)  
- [x] No secrets in zip  
- [x] TEST suspend flagged awaiting owner  

---

## Deliverables

- `00-fleahub-zips/310.1-C1-ENCERRAMENTO-BLOQUEIO-TEST-FLEABER.zip` + `.sha256`  
- `HANDOFF_C3.md`  
- This review + fails table + updated `A4_REPORT.md`
