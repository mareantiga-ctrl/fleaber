# Inventory — NIF / faturação / Moloni / seller types (Mission 321 · FSA-123)

**Europe/Lisbon:** 2026-12-14 ~15:00  
**Track A (keep):** Owner decisions ZIP `00-fleahub-zips/321-C1-E01.1-owner-decisions-20261214_144826.zip` SHA `BA4067AE…` · DPD OFF · orphans leave · Stripe/assist→Owner+C3 · `OWNER_DECISIONS_321_POST.md`  
**Track B (this):** Owner req 2–4 — NIF/faturação + Particular|Profissional antes da 1.ª venda + DAC7/display  
**Flags:** Stripe TEST · DPD OFF · NO-GO · **no real fiscal docs** · no auto-C3

---

## 1) Seller NIF / professional (EXISTS)

| Surface | Location | Notes |
|---|---|---|
| Table | `public.seller_trade_profiles` | `nif`, `trade_name`, `legal_name`, address, phone, email, docs |
| Docs | `seller_trade_documents` + bucket `seller-trade-docs` | Private |
| App model | `lib/utils/seller_professional.dart` → `SellerTradeProfile` | NIF private; public snapshot **without** NIF |
| UI Conta | `lib/pages/conta/dados_profissionais_section.dart` | Opt-in switch «Sou vendedor profissional» |
| Admin | `lib/admin/admin_seller_trade_tab.dart` | Sees NIF in queue |
| Badge | `ProfessionalSellerBadge` + `MarketplaceProductCard.showProfessionalBadge` | **Only if verified** (119.7) |
| Guards | `seller_trade_can_sell`, product/order triggers | Suspends sales if trader ≠ verified |
| Order flag | `orders.seller_professional_at_pay` | Snapshot at pay for B2C hold |

**Gap:** declaration is **optional**. Undeclared users can sell as implicit particular. Owner wants **mandatory Particular \| Profissional before first sale**.

---

## 2) Buyer NIF / billing / fatura (MISSING)

| Need | Status |
|---|---|
| Checkout optional NIF | **Absent** — no field in live bag / bundle checkout |
| Conta — dados faturação comprador | **Absent** — profiles has shipping + `legal_full_name` only |
| `orders` buyer fiscal snapshot | **Absent** — no `buyer_invoice_*` |
| `checkout_attempts` fiscal | **Absent** |
| Consumidor final path | **Absent** as explicit choice |
| NIF validator PT | **Absent** in app |

---

## 3) Moloni (SIM only — keep blocked)

| Piece | Status |
|---|---|
| `moloni_companies.nif` | Company NIF (platform/seller companies) |
| `moloni_document_jobs` | Queue invoice/NC — `status=simulated`, `mode=simulate`, `emitted_real_blocked` |
| Buyer on job | `buyer_user_id` only — **no** client NIF/name/consumidor_final columns |
| Edge `moloni-api` | OAuth + products sync; companies return `vat` from Moloni API |
| Real emit | **GO blocked** (Owner: no real fiscal docs this round) |

---

## 4) Seller types / DAC7 / display

| Piece | Status |
|---|---|
| Particular vs Profissional | Soft opt-in; badge only verified Pro |
| First-sale gate | **Absent** — `can_sell` = true if no trader row |
| Explicit `seller_kind` | **Absent** |
| DAC7 notice / ack / thresholds | **Absent** in schema + UI |
| Type visible on listing | Pro badge only; Particular = no badge (OK) |
| App↔Hub parity Conta | `DadosProfissionaisSection` shared (dense Hub) |

PROD counts (inventory probe): `seller_trade_profiles` total 6 · traders 2 · verified 1.

---

## 5) Gaps to implement (C1 — this branch)

1. **Buyer billing:** profiles + order snapshot + Conta section + optional checkout NIF / consumidor final (persist; no Moloni real emit).
2. **Seller kind gate:** `seller_kind` + declare RPC + update `seller_trade_can_sell` + UI before Novo Anúncio / publish.
3. **DAC7:** ack timestamp + version stub + Master legal questions in `DECISIONS_MASTER_NIF_SELLER_321.md`.
4. **Moloni jobs:** store buyer fiscal snapshot on simulate meta/columns (still simulate-only).
5. Proofs + ZIP; bake Hub/APK after code lands.

---

## 6) Evidence files

- `tool/reports/mission-321/provas/nif_seller_schema_inventory_321.json`
- `tool/reports/mission-321/provas/nif_seller_schema_detail_321.json`
