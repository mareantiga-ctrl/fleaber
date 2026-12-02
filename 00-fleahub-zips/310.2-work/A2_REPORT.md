# A2_REPORT — Mission 310.2 (Financeiro + backend FIX_NOW)

**Agent:** A2 · **Worktree:** `C:\Users\Casa\Desktop\Fleaber\fleaber-wt-a2-3102`  
**Branch:** `cursor/a2-3102-ledger-orphans-refunds-bdfe`  
**When:** 2026-12-02 Europe/Lisbon  
**Authorized BD:** PRODUCTION `bpmpkzwnrbmuqnhgdscf` (CredMan `FleaberProdPostgres`)  
**Stripe:** TEST inside PROD (CredMan `FleaberStripeSecretTest`) · **no LIVE money moves**  
**Policy:** **NO-GO** · no C3 · no #60 · keep holds 128.45 / 14.15 · no fake money · no invent ledger  
**Primary checkout:** NOT used (A1 exclusive). All edits/commits from this worktree only.

Provas: `00-fleahub-zips/310.2-work/A2/provas/` (+ mirror `tool/reports/mission-310.2/A2/provas/`).

---

## Per-ID results (A4 Phase1 FIX_NOW)

| ID | Result | Evidence / note |
|---|---|---|
| `OM-A2-3102-LEDGER6` | **FIXED** | 6/6 historical settle `http_500` closed (`ignored`×4 cancelado* · `processed`×2 `0b76fb11` enviado). `error_n=0`. Repro gap fixed in webhook liquidated sets (+`cancelado*`). |
| `OM-A2-3102-ORPHAN-20570` | **FIXED_PREVENTION_REGISTRY** | Root cause: 25/30 PIs have `order_id` meta pointing to **deleted** BD orders; sum still **205.70 €** unrefunded TEST. Registry `stripe_orphan_payment_intents` seeded (30). **No** mass refund / **no** wallet invent. Awaiting owner auth for TEST refunds. |
| `OM-A2-3102-AUTO-REFUND` | **FIXED_PATH** | `charge.refunded` / `refund.updated` → `verified_op` + `batata_finalize_stripe_order_refund`. Past `48fbe3f2` / `0dd0e95e` remain sealed from 310.1 (no confirm receipt). Liquidated set now covers cancelado* for future settle races. |
| `OM-A2-3102-HOLDS` | **KEEP** | 128.45 + 14.15 still `under_review` before/after ops. |
| `F-A4-301-003` | **FIXED** | Stock: hub_published no longer hides items **during broadcast**. PROD fn applied. |
| `F-A4-301-004` | **FIXED** | Engine/service_role bypass already live (C1-308); visitor opacity preserved outside broadcast. |
| `F-A1-301-CPI-DEFAULT-QTY` | **FIXED_IN_REPO** | CPI no longer invents `available_qty ?? 1`; fail-closed sold after pay when stock opaque. |
| `F-A2-3011-002-ORPHAN-PAY` | **FIXED_IN_REPO** | Cancel unpaid → RPC + `expire_checkout_session`; chat seller-cancel + live bag catch now expire CS (residual hole closed). |
| `RT-A2-295-002-RESUME-PAY` | **FIXED_IN_REPO** | Expired CS → clear + `openretry` fresh idempotency key. |
| `RT-SESSION-EXPIRE-RESUME` | **FIXED_IN_REPO** | Same path as resume. |
| `RT-HAND-ENVIADO` | **FIXED_VERIFIED** | Seller JWT ROLLBACK: `batata_seller_mark_hand_enviado` → `ok` + `enviado` on hand order `65a3bde8`. |
| `F-A2-299-002` | **FIXED_VERIFIED** | Hand path OK; `dpd_pickup` explicitly **rejected** (`not_hand_delivery`). |
| `F-A1-303-HAND-CHAT-PREVIEW` | **FIXED_VERIFIED** | Client hand/raffle previews → allowlisted tokens; PROD allowlist +`entrega em mão confirmada` / `reserva cancelada*` (mig `20261202201000`). `forged=false`. |
| `F-A2-3011-005-DISPUTE-EVIDENCE` | **FIXED_GRANTS** | `service_role` SELECT/INSERT/UPDATE on `stripe_disputes` + `stripe_dispute_evidence_uploads`. No dispute row invent. |
| `RT-A2-297-002-STRIPE-SUCCESS-404` | **PASS_PROBE** | `fleaber.pt/stripe-success` HTTP 200/302/303 (not hard 404). |
| `RT-SUCCESS-URL` | **PASS_PROBE** | Same. |
| `RT-C3-297-002-CHECKOUT-RETURN-CT` | **PASS_PROBE** | Success CT HTML ok. |
| `F-A4-301-009` | **PARTIAL_A2_A3** | Success/cancel OK; `/g/pay` apex soft-404 residual → A3 surface. |
| `STRIPE-RETURN-AUTH-CHAT` | **VERIFY_NEEDED** | Needs authenticated Stripe TEST return cycle (path present). |
| `RT-A2-2973-CONNECT-SYNC-AFTER-ONBOARD` | **FIXED_IN_REPO** | Wallet `_refresh` / resume → `create-connect-account` `sync_only` (+ webhook `account.updated`). |
| `IBAN-CONNECT-TEST` | **VERIFY_OWNER** | Needs owner Connect TEST onboard — not a code blocker. |

---

## What changed (this round)

### PROD DB (applied)
- Migration `20261202196000_a2_3102_…batata.sql`:
  - `batata_live_item_stock` — broadcast visibility without `hub_published`
  - `stripe_orphan_payment_intents` registry (evidence-only)
  - `batata_seller_mark_hand_enviado` — reject `dpd_*` carriers
- Migration `20261202201000_a2_3102_chat_preview_hand_cancel_allowlist_batata.sql` — allowlist hand + reserva cancelada*
- Ledger `error` ×6 → closed (`error_n=0`)
- Orphan registry seeded with 30 TEST PIs (205.70 €) · status `awaiting_owner_refund_auth`
- Holds unchanged

### Repo (worktree) — residual explore follow-up
- `lib/chat_page/chat_page_widget.dart` — seller cancel → `applyOrderCancelAndRelist` (expire CS); hand/raffle preview allowlisted
- `lib/utils/live_in_stream_checkout.dart` — bag catch cancel + expire CS
- `lib/wallet/wallet_service.dart` + `wallet_page_widget.dart` — Connect `sync_only` on resume/refresh
- `supabase/functions/stripe-webhook/index.ts` — liquidated/idempotent sets include `cancelado*`
- Migrations + scripts + provas under `00-fleahub-zips/310.2-work/`

### Edge deploy (A2, worktree) — DONE
- **Confirmed NOT deployed before this ask** → deployed now from worktree
- Preflight: PROD full tree (not stub) vs worktree delta = **only** liquidated `cancelado*` (+14/−1)
- Command: `npx supabase functions deploy stripe-webhook --remote=bpmpkzwnrbmuqnhgdscf --no-verify-jwt --yes`
- Post-download probe: PROD `LIQUIDATED_ORDER` includes `cancelado` / `cancelado_reembolsado` / `cancelled`; sha256 matches worktree `e303e17de239a060…`
- Provas: `A2/provas/A2_3102_webhook_predeploy_compare.json`, `…_deploy_log2.txt`, `…_postdeploy_probe.json`, `…_deploy_bd_probe.json`
- **No** orphan mass refunds

### Not done / holds
- Mass Stripe TEST refund of 205.70 € — **owner/Master auth required**
- `STRIPE-RETURN-AUTH-CHAT` / `IBAN-CONNECT-TEST` — owner/device verify
- DPD / tips / rifa / #60 / SSL — **HOLD** per A4

---

## Preservation of 310.1

- PR #15 financial seals (`48fbe3f2` / `0dd0e95e`) not reopened; no confirm receipt invented
- QA holds kept
- Cron/idempotency story from 310.1 untouched

---

## Ficheiros

```
00-fleahub-zips/310.2-work/A2_REPORT.md
00-fleahub-zips/310.2-work/A2/provas/A2_3102_*.json
supabase/migrations/20261202196000_a2_3102_liquidated_cancelado_stock_hub_orphan_registry_batata.sql
supabase/functions/stripe-webhook/index.ts
tool/reports/mission-310.2/A2/_scripts/
```

---

## Resumo

Executable A4→A2 FIX_NOW cleared on PROD where safe: ledger×6 closed, orphan 205.70 documented+registry+prevention (no invent/mass refund), stock broadcast visibility, hand/chat preview verified, dispute grants OK, resume/orphan-pay/CPI fixed in repo, Stripe return probes green. Holds kept. **NO-GO**. Worktree-only delivery.
