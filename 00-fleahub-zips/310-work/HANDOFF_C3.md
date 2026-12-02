# HANDOFF → C3 — Mission 310 (ambientes restabelecidos · NO-GO)

**From:** A4 (integrated review) · **Date:** 2026-12-02 Europe/Lisbon  
**Pack:** `00-fleahub-zips/310-C1-RESTABELECIMENTO-INTEGRAL-AMBIENTES-FLEABER.zip`  
**C3:** independent auditor — **do not treat anything below as PASS** until you re-prove it.

---

## 1. What C1 claims (not your PASS)

Environments were split (App/Hub 3081 → TEST `fxdkn…`; ops/corrections → PROD `bpmp…`).  
Mission 310 restored **seller APK 3100 + Hub 310-C1** to PROD with a real dart-define gate.  
**Buyer TCL still pending 3100.** Financial OPEN remains. **NO-GO.**  
**C1 ≠ C3 PASS.** Matrix **not** reset; **0** lines closed this mission.

---

## 2. Current surfaces (A4 re-probe)

| Surface | State |
|---|---|
| Authorized BD | PROD `bpmpkzwnrbmuqnhgdscf` (CredMan) |
| Hub live | stamp `310-C1` · `3100-c1-20261202_183537` · JS has PROD host (residual TEST strings — verify dial) |
| Seller TCL `JRK7AINR9DIJEQ8P` | APK **3100** |
| Buyer TCL `a698f0de` | **OFFLINE — APK 3100 install still blocked/pending** (A3 retry; device not on USB). Was 3001 historically. Do not treat dual-device App PASS until 3100 is on this unit. |
| Stripe | TEST inside prod · LIVE RO balance 0 · no commercial DPD · ship_by OFF |

---

## 3. Matrix placar (disk — unchanged)

| | |
|---|---:|
| Total | **927** |
| Approved | **814** (570 atual + 240 válido + 4 provisório) |
| FAIL | 51 |
| PARTIAL | 45 |
| BLOCKED | 16 |
| Owner ADIADO | 1 (`RT-A4-2954-001-FLEABER-COM-SSL`) |
| % | **87.8%** |
| Lines closed mission 310 | **0** |

Do **not** restart the matrix. Do **not** write C1 evidence as PASS_ATUAL without your own probe.

---

## 4. The 20 suspended screen retests (from 309)

**Original freeze reason:** App/Hub on TEST while server fixes on PROD.  
**After 310:** seller+Hub on PROD → these are **eligible to schedule** (not auto-cleared).  
**Prefer:** wait until buyer `a698f0de` has APK 3100 for dual-device items.  
**Disposition until you pass them:** keep prior states; phrase remains “reteste após coincidência de base” → now “reteste na base PROD alinhada (pós-310)”.

### Ficha / login (4)

| ID | Locus | Prior state |
|---|---|---|
| `F-A3-303-HUB-PRODUCT-NOT-FOUND-ANON` | Worklist | FAIL_CONFIRMADO |
| `RT-D01-0201-HAP-0009` | Matrix | PASS_ATUAL |
| `RT-D14-0402-HAP-0454` | Matrix | PASS_PROVISORIO |
| `RT-D14-0403-HAP-0456` | Matrix | PARTIAL |

### Rifa / handle (4) — includes #60

| ID | Locus | Prior state |
|---|---|---|
| `TIPS-RIFA-E2E` | Worklist · **pedido humano #60** | POR_TESTAR |
| `GAP-A4-2972-RAFFLE-01` | Matrix | BLOCKED |
| `RT-A3-299-TIPS-RAFFLE` | Matrix | BLOCKED |
| `RT-A3-2972-GAP-PUSH-TIPS-RAFFLE` | Matrix | BLOCKED |

### Stock titular (3)

| ID | Locus | Prior state |
|---|---|---|
| `F-A4-301-003` | Worklist | FAIL_CONFIRMADO |
| `F-A4-301-004` | Worklist | FAIL_CONFIRMADO |
| `RT-F-A4-297-001` | Matrix | FAIL_ATUAL |

### Edge / pagamento / carteira (9)

| ID | Locus | Prior state |
|---|---|---|
| `STRIPE-RETURN-AUTH-CHAT` | Worklist | POR_TESTAR |
| `RT-A2-297-002-STRIPE-SUCCESS-404` | Matrix | FAIL_ATUAL |
| `RT-SUCCESS-URL` | Matrix | FAIL_ATUAL |
| `RT-C3-297-002-CHECKOUT-RETURN-CT` | Matrix | FAIL_ATUAL |
| `F-A4-301-009` | Worklist | FAIL_CONFIRMADO |
| `IBAN-CONNECT-TEST` | Worklist | POR_TESTAR |
| `RT-A2-2973-CONNECT-SYNC-AFTER-ONBOARD` | Matrix | FAIL_ATUAL |
| `RT-A3-2972-GAP-WALLET-WITHDRAW` | Matrix | PARTIAL |
| `RT-A2-2973-TIP-STRIPE-PAY` | Matrix | BLOCKED |

Count: **20** (13 in matrix · 7 worklist-only).

---

## 5. Pedido humano #60

**#60 = tips + raffles E2E (`TIPS-RIFA-E2E` and related).**  
**Do not ask the owner to run #60** until:

1. Buyer APK 3100 installed  
2. You confirm App+Hub dial PROD at runtime  
3. Master authorizes a live tip/raffle window under Stripe TEST / DPD OFF  

Until then #60 stays **suspended** (not a new FAIL).

---

## 6. Hard OPEN / safety flags

| ID | Flag |
|---|---|
| Order `48fbe3f2` | **OPEN** — `enviado`, refund id null, ignored `charge.refunded`. **Do not confirm receipt.** |
| QA wallets 128.45 + 14.15 | `risk_status=under_review` (A1) — do not clear casually |
| Buyer `a698f0de` | **Pending APK 3100** |
| Live Hub JS | Residual staging string hits — verify actual auth host |
| Cron orphans (3× `entregue`) | May auto-`concluido` on `*/15`; A1 dry-run: no wallet credit — spot-check |

---

## 7. Suggested C3 first probes (order)

1. Runtime host: seller logcat / Hub network → `bpmp…` only for API  
2. Install/verify buyer 3100 when device returns  
3. Guest Hub product card (was false causality on TEST)  
4. Sample of the 20 — **not** all in one GO claim  
5. Finance: read-only `48fbe3f2` + wallet holds  
6. **No #60** until Master  

---

## 8. Pack index (high level)

- Peer reports: A1 / A2 / A3 / A4 P1 + P2 review  
- A2 patch + provas (SQL before/after, idempotency JSON)  
- A3 evidence (gates, stamps, divergence doc, APK **SHA only**)  
- A1 env/finance provas (no secrets)  
- This handoff  

**GO comercial:** **NO-GO.**
