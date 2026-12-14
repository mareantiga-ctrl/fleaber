# DECISIONS_MASTER — NIF / faturação / seller types / DAC7

**Europe/Lisbon:** 2026-12-14 ~15:05  
**Audience:** Master (legal + commercial) + Owner  
**C1 stance:** Implement product/data plumbing **without** inventing fiscal law. Real Moloni emit stays **blocked**. Flag open questions **early**.

**Track A intact:** `OWNER_DECISIONS_321_POST.md` + ZIP `321-C1-E01.1-owner-decisions-20261214_144826.zip` (SHA `BA4067AE…`) — Stripe defer, DPD OFF, orphans leave, platform/iOS as decided.

---

## Already decided (Owner — do not reopen)

| # | Decision |
|---|---|
| O1 | Buyer NIF at checkout = **optional**; support **consumidor final** |
| O2 | Conta must hold buyer billing data |
| O3 | Moloni path prepared; **no real fiscal documents** this round |
| O4 | Seller must choose **Particular \| Profissional before first sale** |
| O5 | Type visible; rules differ by type; DAC7 relevance flagged |
| O6 | App ↔ Hub parity; Stripe TEST; DPD OFF; NO-GO |

---

## OPEN — Master legal / commercial (need answers before PASS FIRME / launch)

### L1 — Who is the issuer of the sales invoice?
- **A)** Seller’s own Moloni company (multi-empresa)  
- **B)** Platform (Mare Antiga) as marketplace issuer  
- **C)** Mixed by seller_kind  
**Impact:** `moloni_companies.seller_id` wiring, buyer NIF destination, NC flows.  
**C1 interim:** store buyer fiscal snapshot; simulate jobs only.

### L2 — Consumidor final (PT)
When buyer skips NIF:
- Is «consumidor final» always allowed for C2C Particular?  
- For B2C Profissional verified, is NIF **recommended** or **mandatory** above €X?  
**C1 interim:** optional NIF + explicit «Sem NIF (consumidor final)» checkbox; no legal claim beyond UI copy.

### L3 — DAC7 / platform reporting
- Is Fleaber an **DAC7 reporting platform** for PT/EU from day-1 launch?  
- Thresholds (transactions / €) and seller_kind mapping?  
- Must Particular ack a DAC7 notice before first sale?  
**C1 interim:** `dac7_notice_ack_at` + version string; notice text = **placeholder pending counsel** (not legal advice).

### L4 — Particular vs Profissional legal definition
- Self-declaration sufficient, or KYC/docs always for Pro?  
- Current code: Pro → verification queue → badge only if verified; sales suspended until verified.  
**Confirm:** keep 119.7 (badge=verified only)? Owner UI says type visible — Particular = no badge OK?

### L5 — Grandfather existing sellers
Sellers with live listings and no explicit kind:
- **C1 default:** backfill `seller_kind=particular` (or `professional` if already trader).  
**Master confirm** or force re-ack at next login?

### L6 — Protection fee (Seguro Fleaber) on fiscal docs
Already `protection_treatment=platform_own_document` + accountant pending.  
**Confirm** before any real emit.

### L7 — IVA regime
`fiscal_regime=pending_accountant` on companies.  
**No** C1 choice of margin scheme / normal IVA without accountant GO.

### L8 — Cross-border buyers / non-PT NIF
Support only PT NIF check digit for now?  
**C1 interim:** PT 9-digit validator; foreign → free text + flag `invoice_nif_country`.

### L9 — Data retention / RGPD
Buyer NIF on orders + profiles — retention period aligned with fiscal law (typically multi-year).  
**Need** retention policy text for privacy notice update (not this code round).

### L10 — Commercial: fees by seller type
Different commission / Seguro / payout rules for Particular vs Pro?  
**C1:** no fee matrix change until Master+Owner say so (BATATA).

---

## C1 implementation binding (until Master replies)

1. Ship schema + UI for buyer billing + seller_kind gate + DAC7 ack stub.  
2. Never call Moloni live emit (`mode=simulate` / `emitted_real_blocked`).  
3. Do not weaken RLS / NIF privacy (buyer+seller NIF never public).  
4. Do not change Stripe/DPD/orphan decisions from Track A.  
5. `goal_complete=false` until Owner ack; FIXED_CODE ≠ PASS FIRME.

---

## Status board

| ID | Topic | State |
|---|---|---|
| L1 | Invoice issuer | **OPEN Master** |
| L2 | Consumidor final rules | **OPEN Master** |
| L3 | DAC7 scope | **OPEN Master** |
| L4 | Pro verification bar | **OPEN** (default keep 119.7) |
| L5 | Grandfather | **C1 proposes backfill** — confirm |
| L6 | Protection fee doc | **OPEN accountant** |
| L7 | IVA regime | **blocked accountant** |
| L8 | Non-PT NIF | **C1 PT-first** |
| L9 | Retention | **OPEN Master** |
| L10 | Fees by type | **no change** |
