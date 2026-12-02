# A1_REPORT — Mission 310 (Backend / Stripe / financial safety / environments)

**Agent:** A1 · **Branch:** `cursor/a1-310-backend-stripe-env-495b`  
**Base product tip:** `cursor/c1-3081-repo-protect` @ `87b3d43`  
**When:** 2026-12-02 Europe/Lisbon  
**Authorized BD:** PRODUCTION `bpmpkzwnrbmuqnhgdscf` via CredMan `FleaberProdPostgres` (pooler `postgres.bpmpkzwnrbmuqnhgdscf`). Confirmed before any write. MCP does **not** list prod.  
**Policy:** NO-GO · Stripe TEST inside prod · DPD QA · no LIVE money moves · no C3 · no secrets in ZIPs.

Provas: `00-fleahub-zips/310-work/provas/` (+ mirror `tool/reports/mission-310/A1/provas/`).

---

## Veredictos

| # | Tema | Veredicto |
|---|---|---|
| 0 | Gate PROD CredMan `bpmp…` | **PASS** |
| 1 | Map real vs test | **PASS** (documented) |
| 2 | Stripe TEST vs LIVE RO | **PARTIAL** — LIVE RO OK; TEST API **BLOCKED** (no `FleaberStripeSecretTest`) |
| 3 | Financial gate 128.45 / 37.50 / 52.98 / 205.70 / ledger×6 / `48fbe3f2` / QA276 14.15 | **PASS técnico** locations; **OPEN** residual risks below |
| 4 | Protect QA from LIVE payouts | **APPLIED** — `risk_status=under_review` on seed 128.45 + QA276 14.15 (balances unchanged) |
| 5 | A2 hand-cron orphans (3× `entregue` Oct-2026) → wallet release | **SAFE for next `*/15`** (ROLLBACK dry-run) |
| 6 | Silent test fallbacks (A1 scope) | **FIXED** in `supabase.dart`, webhook README, deploy_safe |
| 7 | Test-project backup+isolate plan | **DOCUMENTED** (no delete) |
| 8 | Coord A3 dart-define | **ANNOUNCED** (`A1_A3_DART_DEFINE_ANNOUNCE.md`) |
| — | GO comercial | **NO-GO** |

---

## 1. Environment map

| Role | Ref | Access |
|---|---|---|
| **Authorized production** | `bpmpkzwnrbmuqnhgdscf` | CredMan + `tool/live_ops_production.env` |
| **Test (isolate, do not deliver)** | `fxdknzrqjenzqcvnwqqq` | Historical app default; APK 3081 / Hub 3081 per C3 309 |
| MCP other | `xmtzk…` INACTIVE, `nwhm…`, `jueb…` | Never fall back |

Stripe CredMan: `FleaberStripeSecretTest` **MISSING**; `FleaberStripeSecretLive` present; webhook secrets test+live present.

Detail: `A1_ENV_AND_TEST_PROJECT_PLAN.md`.

---

## 2. Stripe LIVE read-only (no money moves)

Prova: `provas/A1_310_STRIPE_LIVE_RO.json`

- Key prefix `sk_live`
- Balance available EUR **0** · pending EUR **0**
- Platform charges/payouts/details_submitted = true (PT)
- **No** Transfer / Payout / Refund / Charge created

TEST API reconfirm of 205.70 orphan PIs / refund `re_3Ug2Ag…` for `48fbe3f2`: **BLOCKED** without `sk_test`.

---

## 3. Financial gate (PROD read 18:21 UTC)

### 3.1 128.45 € seed (`ee7dbdb2` / `vendedora-prod`)

- Balance **128.45**, held 0, was `risk_status=clear` → now **`under_review`** (A1-310 hold)
- 8 txs all `h1132-test` / `m2761`; tx sum = 128.45; **0** payout ledger rows ever
- Connect id present; Connect flags null/unsynced on this wallet
- **Levantável em LIVE** se GO/piloto ligasse **antes** do hold — hold blocks `batata_wallet_payout_debit` (`under_review`)

### 3.2 QA276 14.15 € (`d7d625ac`, email `teste@teste.pt`, handle `qa2971s242873`)

- Balance **14.15**, held 0, Connect charges/payouts **enabled**, transfers `active`
- No IBAN; external payments off
- Now **`under_review`** same hold reason — blocks LIVE payout debit

### 3.3 37.50 € / 52.98 €

- Set A (3×12.50, synth `pi_test_2801_`) sum 37.50 — release refuses synth PI  
- Set B (3×12.50, no cents/PI) sum 37.50 — release refuses  
- 52.98 = four ghost orders on seed seller — release refuses  
- **0** wallet txs for these orders

### 3.4 205.70 €

- **0** rows in wallets / wallet_transactions / orders at 205.70  
- Stripe TEST reconfirm **BLOCKED** (no test secret)

### 3.5 Six ledger `error` rows

Still **error=6, ignored=82, processed=67**. All `http_500` settle. Unannotated.  
`0b76fb11` remains `enviado` (not pay-after-cancel) — do **not** annotate as refunded.

### 3.6 Order `48fbe3f2` — OPEN

- Status `enviado`, 3.28 €, 328¢, real PI shape, `cs_test_…`, mode test, hand  
- `stripe_refund_id` **null**; `charge.refunded` event **ignored** (26 Nov)  
- Release would credit if someone confirms receipt → `concluido` (BD has no refund id; release does not ask Stripe)  
- **Do not confirm receipt** until authorized reconciliation  
- Sister `0dd0e95e` cancelado — not on release door

Provas: `A1_310_HISTORICAL_AMOUNTS.json`, `A1_310_LEDGER_ERRORS.json`, `A1_310_ORDER_48fbe3f2.json`, `A1_310_QA_PAYOUT_HOLDS.json`.

---

## 4. A2 hand-cron heads-up — folded into gate

A2 fixed `batata_auto_conclude_delivery_cron` (no `orders.updated_at`). Next `*/15` will naturally conclude **3** Oct-2026 `entregue` orphans:

- `c437cfb4…` 4.50 €  
- `361b30cc…` 9.99 €  
- `d02ec800…` 12.50 €  

Seller = seed `ee7dbdb2` (now under_review). All three: **null** `amount_paid_cents`, **no** PI, **no** session, mode `test`, no refund id.

Path: cron does not call release directly, but trigger `trg_batata_orders_release_wallet_on_concluido` → `batata_orders_try_release_wallet_on_concluido` → release RPC.

**ROLLBACK dry-run (no persistent write):**

| Check | Result |
|---|---|
| Direct `batata_release_seller_wallet_for_order` ×3 | `false`, balance 128.45 unchanged, 0 new txs |
| `UPDATE status=concluido` on one orphan | trigger ran; **no credit**; release flag still false |

**Veredict:** SAFE for next cron tick — authority filters no-op these ghosts. They may move to `concluido` without wallet movement.  
Still watch: any future change that weakens “no cents / no PI” guards.

Provas: `A1_310_CRON_ORPHAN_RELEASE_WATCH.json`, `A1_310_CONCLUIDO_RELEASE_PATHS.json`, `A1_310_ORPHAN_RELEASE_DRYRUN.json`.

---

## 5. Code / process changes (this branch)

| File | Change |
|---|---|
| `lib/backend/supabase/supabase.dart` | `String.fromEnvironment` for URL/anon/env; **refuse** silent test fallback when `FLEABER_ENV=production` or URL set without anon |
| `test/fleaber_supabase_env_gate_test.dart` | Negative + positive unit tests (**4 passed**) |
| `supabase/functions/stripe-webhook/README.md` | Prod + `deploy_edge_functions_safe` only; no staging deploy recipe |
| `tool/deploy_edge_functions_safe.ps1` | Refuse empty / unknown ProjectRef |
| PROD wallets (SQL) | `under_review` hold on 128.45 + 14.15 |

A3 must bake every delivery with:

`--dart-define=FLEABER_ENV=production` + `FLEABER_SUPABASE_URL` + `FLEABER_SUPABASE_ANON_KEY`  
→ see `A1_A3_DART_DEFINE_ANNOUNCE.md`.

---

## 6. Open / blocked (Master)

| Item | State |
|---|---|
| Reconcile `48fbe3f2` refund into BD (official path) | OPEN — no receipt confirm until then |
| Annotate 6 ledger errors (corrected note; not `0b76fb11` as refund) | OPEN optional |
| Stripe TEST key into CredMan | BLOCKED tooling |
| Reconfirm 205.70 TEST orphans | BLOCKED |
| Clear `under_review` on QA wallets | Only at go-live after reconciliation |
| Test project dump + isolate | PLAN only — owner CLI |
| GO | **NO-GO** |

---

## 7. Anti-regression checked

- Balances 128.45 / 14.15 unchanged after hold  
- No Stripe LIVE write  
- Orphan dry-run rolled back  
- `flutter test test/fleaber_supabase_env_gate_test.dart` → 4 passed  
- BATATA: no removal of PASS features; no live player / Arena / Mux edits  
