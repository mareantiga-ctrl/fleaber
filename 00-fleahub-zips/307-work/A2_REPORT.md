# A2 Report — Mission 307 (Reservations, orders & logistics)

**Agent:** A2 · Commander C1 · Fleaber Mission 307  
**Machine:** Windows DESKTOP-7V43EAE  
**Repo:** `C:\Users\Casa\Desktop\Fleaber\fleaber` (confirmed)  
**Branch:** `cursor/a2-reservations-logistics-ec44`  
**Drafted:** 2026-12-01 ~18:45 Europe/Lisbon  
**Policy:** NO-GO · Stripe TEST · DPD comercial OFF (QA events only) · 300.1 reservation policy preserved · no mass financial rewrite  

---

## 0. Baseline

| Check | Result |
|-------|--------|
| Repo path | Confirmed |
| ZIPs 303/304 | Indexed under `00-fleahub-zips/` (+ extracts in `307-work/`) |
| Active lives | **0** (probe) |
| Stripe / DPD defaults (admin UI) | `stripe=test` · `dpd=qa` |
| Hub stamp in this checkout tree | Still `268-C1…` in `deploy/fleaber_pt/fleahub/` (artefact drift vs 304 claim — A4 also flagged) |
| Soft-hold in `batata_reserve_with_policy` | **Absent** |
| 45 min TTL | **Present** |
| Device TCL | Not claimed (exclusive rule) |

Evidence: `00-fleahub-zips/307-work/a2-provas/A2_307_BASELINE_PROBE.json`

---

## 1. Scope findings — reconciliation (A2)

Classification vocabulary per brief. C1 fix ≠ independent PASS.

| Finding | 303 | 304 claim | A2-307 action | A2 status |
|---------|-----|-----------|---------------|-----------|
| F-A1-303-HAND-CHAT-TRIGGER | FAIL P0 | Allowlist preview | Prod verify `forged=false`; seller JWT RPC dry-run `ok:true` + rollback | **Verificação técnica C1** · Corrigido aguarda reteste C3/E2E |
| F-A3-303-SEM-BOTAO-ENVIADO | FAIL | Marcar como enviado | Code present (`chat_page`); no new change | Corrigido aguarda reteste C3 |
| F-A3-303-ENCOMENDAS-ENTREGUE-EM-PROCESSAMENTO | FAIL | Map Entregue | Phrase map present; bundle util now aggregates `entregue` | Corrigido aguarda reteste C3 |
| F-A3-303-AVALIAR-SO-INFORMATIVO | FAIL | Avaliar CTA | CTA present when `canRate` | Corrigido aguarda reteste C3 |
| F-A3-303-PROPOSTA-CHAT-ANTIGO | FAIL | Still open | `forceNew: true` + navigate H10 Mensagens | **Corrigido aguarda reteste C3** |
| F-A3-303-CICLO-DPD-SEM-ESTADOS-INTERMEDIOS | FAIL | Open | `dpd_phase` + timestamps + sync + UI phrases + notifs | **Corrigido aguarda reteste C3** (QA ordered events) |
| F-A3-303-CICLO-DPD-SALTADO / STATUS-CONCLUIDA-PREMATURA | FAIL | Open | Ordered phase path (no jump); notifs on enviado/entregue/phases | Parcial → Corrigido aguarda reteste (full owner cycle still needed) |
| Stock pending no-block / concurrency / last unit | PASS 303 A1 | — | Policy re-verified in prod function source | **PASS** (technical, inherit 303 A1 concurrency PASS) |
| ~18 hand `pago` stuck | Impact note | — | Documented **19** rows; **no mass status rewrite** | **Necessita humano** (unstick one-by-one / owner) |
| Money `amount_paid_cents` vs `price_total` | Brief “inconsistent paid” | — | Probe: **0** mismatches among paid statuses | Documented — not a mass money defect |
| Commercial-cycle notifications | Gap | — | Triggers for shipped/delivered + dpd phases | Corrigido aguarda reteste C3 |

Rows CSV: `00-fleahub-zips/307-work/A2_FINDINGS_RECONCILIATION.csv`

---

## 2. Hand delivery chat trigger

**Root cause (303):** status→`enviado` trigger wrote `last_message='Encomenda enviada'` → `chat_inbox_preview_forbidden`.

**304:** allowlist + status chat card.

**A2-307 prod verify (read + txn rollback only):**
- `batata_chat_is_forged_inbox_preview('Encomenda enviada') = false`
- `batata_seller_mark_hand_enviado(4182f2f4-…)` as seller JWT → `ok:true`, `status=enviado`, then **rolled back** to `pago`

Evidence: `a2-provas/A2_307_HAND_RPC_ROLLBACK.json`

**Stuck hand `pago`:** 19 orders listed in `a2-provas/A2_307_HAND_PAGO_LIST.json`.  
Do **not** mass-force to `enviado`. Seller can now mark individually after APK with 304 path; owner may batch later.

---

## 3. DPD full cycle + intermediate states

**Problem:** `orders.status` CHECK only `pago|enviado|entregue|concluido`; tracking sync collapsed accept/transit/pickup → all `enviado`.

**Repair (additive, DPD comercial still OFF):**
1. Migration `supabase/migrations/20261201183000_c1_307_a2_dpd_phase_cycle_notif_batata.sql` **applied to prod**
   - Columns: `dpd_phase`, `dpd_transit_at`, `dpd_pickup_at`
   - Notifs on phase accept/transit/pickup
   - Notifs on status→enviado / →entregue
   - Stamp `labeled` when label/tracking first set
2. Edge `dpd-tracking-sync` writes distinct `dpd_phase` while keeping status `enviado` until `delivered`
3. UI: `orderStatusDisplayPhrase(..., dpdPhase:)` → Aceite / Em trânsito / Disponível no ponto
4. Chat shipped card shows phase line; Encomendas + bundle util pass `dpdPhase`

**Ordered phase notif proof (rollback):** `a2-provas/A2_307_DPD_PHASE_ORDERED_ROLLBACK.json`

**Still needs:** C3/owner QA event sequence accept→transit→pickup→delivered on a live TEST order (never jump). Edge function redeploy for tracking-sync. APK with phrase mapping.

---

## 4. Propostas / CHAT-MULTI

**Repair:**
- `createBuyerPriceOffer` → `ensureSellerChat(..., forceNew: true)`
- Product details → `openH10Conversation` after send (fallback snackbar «Abre Mensagens»)

Files: `lib/batata_offer_actions.dart`, `lib/product_details/product_details_page_widget.dart`

---

## 5. Avaliações / Entregue mapping / Marcar enviado

Code already present from 304 in tree:
- Avaliar CTA on completed card (`canRate`)
- `entregue` → «Entregue»
- Label then «Marcar como enviado»

A2 hardened bundle aggregate for `entregue` + phase visuals. Independent PASS still blocked until C3 device retest.

---

## 6. Stock / concurrency / 300.1

- Pending does **not** soft-hold (prod function def check)
- 45 minutes TTL present
- Inherit 303 A1: concurrency accept race PASS; pending no-block PASS
- No A2 change that reopens soft-hold / €1 / 40%

---

## 7. Notifications on commercial cycles

Before A2-307: `user_notifications` had `order_paid_*` only among commerce kinds counted (no shipped/delivered/phase).

After migration: emit on enviado, entregue, dpd accept/transit/pickup (dedupe keys). Inbox copy updated in `fleaber_notification_copy.dart`.

---

## 8. Shared checkout / coordination

**Edited (A2):** offers, product details nav, order status phrases, orders getters, encomendas badge, bundle status util, chat shipped card copy, DPD sync edge, A2 migration.  
**Avoided:** `create-payment-intent`, wallet money mass fixes, Hub FB architecture (A3/Master), Stripe return (A1).

**Blockers isolated:**
1. Edge redeploy `dpd-tracking-sync` (code in tree; not verified deployed this turn)
2. APK/Hub rebuild for app UI phrases + proposta nav (3040 claimed; pubspec drift)
3. Owner/C3 full DPD QA ordered cycle on device
4. 19 hand `pago` unstick — human/one-by-one, not mass force
5. Supabase MCP catalog empty after connect — used CredMan pooler (same as 303/304)

---

## 9. Evidence index

| Path | What |
|------|------|
| `00-fleahub-zips/307-work/a2-provas/A2_307_BASELINE_PROBE.json` | Flags, hand count, money mismatch=0, policy |
| `00-fleahub-zips/307-work/a2-provas/A2_307_HAND_RPC_ROLLBACK.json` | Hand enviado RPC OK + rollback |
| `00-fleahub-zips/307-work/a2-provas/A2_307_HAND_PAGO_LIST.json` | 19 stuck hand pago |
| `00-fleahub-zips/307-work/a2-provas/A2_307_DPD_PHASE_ORDERED_ROLLBACK.json` | Phase notifs ordered |
| `00-fleahub-zips/307-work/A2_FINDINGS_RECONCILIATION.csv` | A2 rows |
| `supabase/migrations/20261201183000_c1_307_a2_dpd_phase_cycle_notif_batata.sql` | Applied prod |

---

## 10. Anti-regressions checked

- Soft-hold not reintroduced  
- No mass `UPDATE` of paid money columns  
- DPD comercial not enabled (`ops` stays QA; tracking sync still gated by env flag)  
- Active lives left at 0  
- JSON chat kinds not expanded (assert allowlist untouched) — phases via column+notif+UI only  
