# A2_REPORT — Mission 310.2 (Financeiro + backend FIX_NOW)

**Agent:** A2 · **Worktree:** `C:\Users\Casa\Desktop\Fleaber\fleaber-wt-a2-3102`  
**Branch:** `cursor/a2-3102-ledger-orphans-refunds-bdfe`  
**When:** 2026-12-02 Europe/Lisbon  
**Authorized BD:** PRODUCTION `bpmpkzwnrbmuqnhgdscf` (CredMan `FleaberProdPostgres`)  
**Stripe:** TEST inside PROD (CredMan `FleaberStripeSecretTest`) · **no LIVE money moves**  
**Policy:** **NO-GO** · no C3 · no #60 · keep holds 128.45 / 14.15 · no fake money · no invent ledger  
**Primary checkout:** NOT used (A1 exclusive). All edits/commits from this worktree only.  
**GO CONDICIONADO:** orphan TEST refunds authorized + executed this round.

Provas: `00-fleahub-zips/310.2-work/A2/provas/` (+ mirror `tool/reports/mission-310.2/A2/provas/`).

---

## Per-ID results (A4 Phase1 FIX_NOW)

| ID | Result | Evidence / note |
|---|---|---|
| `OM-A2-3102-LEDGER6` | **FIXED** | 6/6 historical settle `http_500` closed. PROD webhook liquidated set includes `cancelado*`. |
| `OM-A2-3102-ORPHAN-20570` | **FIXED_REFUNDED_TEST** | 30/30 orphan PIs refunded on Stripe TEST (205.70 €). Per-PI gates: `livemode=false`, no valid BD order, no prior refund, no wallet/verified_op obligations; idempotent keys `fleaber_orphan_3102_<pi>`. Registry → `refunded_test`; unrefunded_cents=0. Evidence preserved. |
| `OM-A2-3102-AUTO-REFUND` | **FIXED_PATH** | `charge.refunded` / `refund.updated` → `verified_op` + finalize. Liquidated cancelado* live on PROD. |
| `OM-A2-3102-HOLDS` | **KEEP** | 128.45 + 14.15 still `under_review` before/after orphan refunds. |
| `F-A4-301-003` | **FIXED** | Stock broadcast visibility without `hub_published`. |
| `F-A4-301-004` | **FIXED** | Engine/service_role bypass live; visitor opacity outside broadcast. |
| `F-A1-301-CPI-DEFAULT-QTY` | **FIXED_DEPLOYED** | PROD `create-payment-intent` sha matches worktree (markers: no invent qty / fail-closed). |
| `F-A2-3011-002-ORPHAN-PAY` | **FIXED_DEPLOYED** | PROD CPI has `expire_checkout_session` + `refundOversold`; client cancel paths expire CS. |
| `RT-A2-295-002-RESUME-PAY` | **FIXED_DEPLOYED** | PROD CPI has `openretry`. |
| `RT-SESSION-EXPIRE-RESUME` | **FIXED_DEPLOYED** | Same. |
| `RT-HAND-ENVIADO` | **FIXED_VERIFIED** | Hand mark RPC OK on PROD. |
| `F-A2-299-002` | **FIXED_VERIFIED** | `dpd_pickup` rejected. |
| `F-A1-303-HAND-CHAT-PREVIEW` | **FIXED_VERIFIED** | Allowlist + client tokens. |
| `F-A2-3011-005-DISPUTE-EVIDENCE` | **FIXED_GRANTS** | service_role grants on dispute tables. |
| `RT-A2-297-002-STRIPE-SUCCESS-404` | **PASS_PROBE** | 200 HTML. |
| `RT-SUCCESS-URL` | **PASS_PROBE** | Same. |
| `RT-C3-297-002-CHECKOUT-RETURN-CT` | **PASS_PROBE** | Success CT HTML ok. |
| `F-A4-301-009` | **PASS_PROBE** | Apex `/g/pay` → `/fleahub/g/pay` 200, no soft-404 copy (reprobe). Guest-pay runtime ownership remains A3. |
| `STRIPE-RETURN-AUTH-CHAT` | **VERIFY_NEEDED** | Needs authenticated Stripe TEST return cycle (path present). |
| `RT-A2-2973-CONNECT-SYNC-AFTER-ONBOARD` | **FIXED_DEPLOYED** | Wallet resume `sync_only`; PROD `create-connect-account` sha matches. |
| `IBAN-CONNECT-TEST` | **VERIFY_OWNER** | Needs owner Connect TEST onboard. |

---

## GO CONDICIONADO — orphan TEST refunds

- Script: `tool/reports/mission-310.2/A2/_scripts/a2_3102_orphan_refund_test.py`
- Result: **refunded_n=30**, **refunded_cents=20570**, **failed_n=0**, **holds_ok=true**
- Provas: `A2_3102_ORPHAN_REFUND_SUMMARY.json`, `…_RESULTS.json`, `…_HOLDS_BEFORE/AFTER.json`
- No wallet invent · no history wipe · registry evidence kept (`refunded_test`)

---

## Edge deploy status (PROD)

| Function | Status |
|---|---|
| `stripe-webhook` | Deployed earlier this mission (liquidated `cancelado*`); reconfirmed |
| `create-payment-intent` | PROD == worktree (no deploy needed) |
| `refund-order` | PROD == worktree |
| `create-connect-account` | PROD == worktree |

Prova: `A2_3102_EDGE_DEPLOY_COMPARE.json`

---

## PR land status

- **PR #19** (this branch → `master`): open, mergeable; waiting **A1 PR #20** merge (or stack clear) before merge per GO CONDICIONADO.
- **PR #21** (A3): open, stacked on A1; A2 will help land after #20 if needed.
- Primary `fleaber` left on A1 branch — not switched.

---

## Not done / holds

- `STRIPE-RETURN-AUTH-CHAT` / `IBAN-CONNECT-TEST` — owner/device verify
- DPD / tips / rifa / #60 / SSL — **HOLD** per A4
- Merge #19 → master — blocked until #20 merges

---

## Preservation of 310.1

- Seals `48fbe3f2` / `0dd0e95e` not reopened
- QA holds kept through orphan refunds
- Cron/idempotency untouched

---

## Resumo

GO CONDICIONADO complete for executable A2 finance: orphan TEST 205.70 € refunded (30/30, gates + evidence), ledger/webhook liquidated cancelado* live, financial edges confirmed on PROD, `/g/pay` apex PASS_PROBE, holds kept. Waiting A1 #20 to merge #19. **NO-GO**. Worktree-only.

### #21 land assist (A2 help, Europe/Lisbon 2026-12-02 ~21:33)
- Rebased A3 tip (detached WT): `9b6225dacb99c3583656a4315e0dd0911836c33d`
- master merge SHA: `6f9ba7be192502e1b6b1c483254e3a184f19ebfb`
- Primary untouched; A3 WT not stolen
- Edge postmerge: `A2/provas/A2_3102_EDGE_POSTMERGE_CONFIRM.json`
- **NO-GO** idle for C1 residual financial
