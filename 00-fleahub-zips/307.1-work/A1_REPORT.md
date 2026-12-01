# A1 — Mission 307.1 (Payments ops)

**Agent:** A1 · `bc-72c89394-1f12-57ec-b7cb-468acd47c4c7`  
**When:** 2026-12-01 (Europe/Lisbon)  
**Rules:** NO-GO · Stripe TEST only · DPD comercial OFF · no secrets · no mass financial force  
**SQL path:** CredMan `FleaberProdPostgres` + pooler (per `A2_OPS_ACCESS_FOR_A1.md`) — MCP catalog empty expected  
**Device:** TCL claimed by A3 — not used

---

## Ops completed

| Action | Result | Evidence |
|--------|--------|----------|
| Apply `20261201120000_c1_307_a1_dispute_cancel_notif_batata.sql` | **OK** | `provas/A1_MIG_DISPUTE_CANCEL_APPLY.json` — uploads INSERT/SELECT/UPDATE true; cancel fn emits buyer/seller |
| Redeploy `create-payment-intent` | **OK** | `provas/A1_CPI_DEPLOY_OK.txt` + `A1_CPI_DEPLOY.log` (project `bpmpkzwnrbmuqnhgdscf`) |
| CPI resume-expired (live retrieve) | In deploy | code marker `RESUME-EXPIRED` / `live_retrieve_not_open` |
| CPI `available_qty ?? 1` → fail-closed | In deploy | `F-A1-301-CPI-DEFAULT-QTY` fixed |
| Wallet €37.50 ×3 orders | Investigated RO | `provas/A1_WALLET_LEGACY_3750.json` |
| Orphan CS on cancelled / unpaid | **0 / 0** | `provas/A1_ORPHAN_CS_GUEST_PROBE.json` |
| Anon `batata_is_admin` EXECUTE | true | same probe |
| Guest recovery `0b76fb11` | still settled (`enviado`, 538¢, stock 1) | same probe — **≠ fresh guest E2E** |

Scripts: `a1-apply-dispute-cancel-mig.py`, `a1-deploy-cpi.py`, `a1-probe-wallet-legacy-3750.py`, `a1-probe-orphan-cs-and-guest.py`

---

## Wallet €37.50 — three orders (individual)

Seller `06ed6f36-acfb-4c36-a3cf-d77a0eeeb451` · buyer `08c9dca8-…` · product `5276deee-…` · created **2026-10-26T17:12:25Z** (same second):

| order_id | status | price | payment_method | amount_paid_cents | PI / CS |
|----------|--------|------:|----------------|------------------:|---------|
| `733e160b-…` | pago | 12.50 | **null** | null | none |
| `05817a90-…` | enviado | 12.50 | **null** | null | none |
| `70652ca0-…` | pago | 12.50 | **null** | null | none |

**Sum = 37.50 €.** No Stripe authority. Looks like Oct fixture/dup — **not** releasable wallet cash.

**A1 action:** tightened UI filter in `wallet_retained_orders.dart` — exclude `payment_method` empty **and** no cents/PI (covers this trio).  
**Not done:** BD status rewrite / wallet balance edit (forbidden without Master).  
**Classification:** Verificação técnica C1 (UI) · BD legado **Necessita humano / Master** only if they want rows archived.

Also noted other ghost seller `ee7dbdb2-…` (4 rows / 52.98 €) — out of €37.50 brief; same rule; no mass force.

---

## Guest Stripe TEST full cycle (follow-up)

| Item | Status |
|------|--------|
| Anon ficha path (GRANT) | Verificação técnica OK (`anon_exec=true`) |
| Historical guest `0b76fb11` | Still paid/settled (`enviado`) — not a fresh cycle |
| **Fresh guest Hosted Pay** order `65a3bde8-…` / CS `cs_test_a0vY95…` | **GUEST-PAY observed** · Stripe paid 3.28 EUR TEST · order `pago` 328¢ · stock sold |
| Webhook | `webhook.checkout.session.settled` (+ `guest_settle_skip_chat` by design) |
| Post-pay Mensagens | Owner: **FAIL** land (not Mensagens) → **F-A3-303-STRIPE-RETURN-HOME** fixed in code |

Evidence: `provas/A1_GUEST_PAY_MONITOR.json`, `A1_GUEST_PAY_DEEP_VERIFY.json`, `A1_STRIPE_RETURN_MENSAGENS_FIX.md`  
Branch: `cursor/a1-guest-stripe-return-mensagens-d399`

---

## Orphan CS / refund

- Cancelled orders still holding `cs_*`: **0**  
- Unpaid pending with `cs_*`: **0**  
- Cancel unpaid RPC present: `batata_commerce_cancel_unpaid_order`  
- Orphan-pay refund code remains in CPI; no live orphan to exercise this round → **Parcial / Não testado** for pay-after-cancel refund fire drill

---

## Version stamp coherence (help)

| Artefact | Seen | Note |
|----------|------|------|
| `pubspec.yaml` | `1.0.0+3071` | Already 307.1 versionCode |
| `deploy/fleaber_pt/version.json` | still `304-C1` / build `3040` | Needs Hub publish pass to `307.1-C1` / `3071` |
| `deploy/fleaber_pt/fleahub/version.json` | build_number `2048`, hub_stamp `244.2-…` | Stale vs pubspec — Hub publish owner/A3 |

A1 did **not** force Hub publish (other agents / OVH). Recommended stamp after APK/Hub: `fleaber_build=3071`, `stamp=307.1-C1`, `mission=307.1`.

---

## Classification counts (307.1 A1)

| Class | n |
|------|--:|
| Verificação técnica C1 (mig+deploy+probes + guest settle) | 7 |
| Corrigido aguarda reteste C3 (DEFAULT-QTY, wallet UI, resume, **return→Mensagens**) | 4 |
| Necessita humano/Master (BD archive of 3 ghosts) | 1 optional |
| PASS independente | 0 |

---

## Blockers remaining

1. **C3/owner retest** Stripe return → Mensagens after Hub/APK publish of return fix  
2. Hub/`version.json` publish to 307.1 — coordinate with Hub publish owner  
3. Optional Master decision on archiving the 3 null-payment orders (UI already filters)

NO-GO preserved. Stripe TEST only. No LIVE. No DPD comercial.
