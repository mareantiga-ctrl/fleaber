# DECISIONS_MASTER — NIF / faturação / seller types / DAC7

**Europe/Lisbon:** 2026-12-14 ~15:40  
**Audience:** Master + Owner + C3  
**Status:** L1–L10 **LOCKED** (Owner/Master answers). Implement in App/Hub + BD. Real Moloni emit **blocked**. Stripe TEST · DPD OFF · NO-GO.

**Track A intact:** `OWNER_DECISIONS_321_POST.md` + ZIP owner-decisions — Stripe defer, DPD OFF, orphans leave.

**Confirm-email 404:** apex `/auth-callback` bridge restored + Hub `/fleahub/auth-callback` (git `b18da1d1`+).

---

## Already decided (Owner — do not reopen)

| # | Decision |
|---|---|
| O1–O6 | Buyer Conta NIF, Moloni simulate-only, seller gate before sale, App↔Hub, Stripe TEST, DPD OFF, NO-GO |

---

## L1–L10 — LOCKED ANSWERS

### L1 — Invoice issuer = **MIXED**
- **Mare Antiga / Fleaber Moloni:** invoices for **platform own services** + **DPD postage** (contract in Mare Antiga name).
- **Pro seller:** invoices **goods via OWN system**; optional attach to order. **Do NOT force Moloni on sellers.**
- **Particular:** occasional personal goods — usually **no** commercial invoice from platform.

### L2 — Consumidor final
- Buyer NIF **optional** for consumidor final **always**.
- NIF **required** when consumer **asks for invoice** OR buyer is **IVA taxable person**.

### L3 — DAC7
- Count from **day 1**.
- Report sellers with **≥30 ops OR >€2000** / calendar year; annual report by **31 Jan**.
- Info **ack before first sale**.
- Thresholds **≠ tax exemption**.

### L4 — Status declaration + Pro KYC
- **Mandatory** status declaration; **no preselect**.
- Pros: KYC/ID + commercial before sell — **reuse Stripe KYC** when possible.
- **Verified Pro badge only after validation.**

### L5 — Existing sellers
- **NO auto status.**
- Declare on **next Conta entry**; must regularize **before new sales**.
- Keep access to **existing orders**.

### L6 — Mare Antiga auto Moloni → buyer
- Separate lines **Proteção Fleaber** + **DPD postage** when applicable (ex. 20+1.65+3.50).
- Hand-delivery / seller-own ship → **only Proteção**.
- Credit notes on refunds needing fiscal correction; **no duplicate docs**.
- DPD contract in **Mare Antiga** name.

### L7 — IVA
- Implement **now**: **23%** included in Proteção+portes national PT continental; **parametrizable**.
- **Do NOT raise** displayed buyer prices to add IVA.
- Accounting split: own / IVA / portes / seller money.
- Real emit blocked until fiscal config validated — **does not block development**.

### L8 — Foreign tax ID
- Alphanumeric + country; **PT-specific** validation for PT.

### L9 — Retention / RGPD
- Keep invoice fiscal data **~10 civil years** PT.
- Allow remove/change **profile** NIF **without** altering historical docs.
- Privacy policy update; **no public exposure**.

### L10 — Commercial terms
- **Same** Particular/Pro: **0 commission**, **0 subscription**, same Proteção, same payout.
- Differentiate **only** if law/Stripe/KYC require.

---

## C1 implementation binding

1. Schema + UI for L1–L10 (this round).  
2. Never call Moloni live emit (`mode=simulate` / `emitted_real_blocked`).  
3. Do not weaken RLS / NIF privacy.  
4. Do not change Stripe/DPD/orphan Track A.  
5. `goal_complete=false` until Owner ack UX; FIXED_CODE ≠ PASS FIRME.

---

## Status board

| ID | Topic | State |
|---|---|---|
| L1 | Invoice issuer | **LOCKED MIXED** |
| L2 | Consumidor final | **LOCKED** |
| L3 | DAC7 | **LOCKED** (v1 notice) |
| L4 | Pro verification | **LOCKED** |
| L5 | Grandfather | **LOCKED** (reset auto-kind) |
| L6 | Protection lines | **LOCKED** (simulate) |
| L7 | IVA 23% included | **LOCKED** (param; emit blocked) |
| L8 | Non-PT NIF | **LOCKED** |
| L9 | Retention 10y | **LOCKED** |
| L10 | Fees equal | **LOCKED** (no fee change) |
