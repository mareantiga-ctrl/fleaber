# HANDOFF → C3 — Mission 310.1 (TEST block close · NO-GO)

**From:** A4 (integrated review) · **Date:** 2026-12-02 Europe/Lisbon  
**Pack:** `00-fleahub-zips/310.1-C1-ENCERRAMENTO-BLOQUEIO-TEST-FLEABER.zip`  
**C3:** independent auditor — **do not treat anything below as PASS** until you re-prove it.  
**C1 ≠ C3 PASS.** Matrix **not** reset.

---

## 1. What C1 claims (not your PASS)

Mission **310.1** closed the delivery path to Supabase TEST `fxdkn…` for App/Hub builds:

- Fail-closed dart-define gate on tip `3c3c99e` (A1)  
- APK **3101** + Hub **310.1-C1** baked/published (A3)  
- Both phones installed **3101** · runtime PROD proofs  
- staging.env quarantined · CLI project-ref → PROD  
- Financial: `48fbe3f2` refund sealed without confirm receipt; QA holds kept  

**NO-GO comercial.** Stripe LIVE OFF · DPD commercial OFF.  
**Supabase TEST project suspend still awaits owner** (evaluated, not paused).

---

## 2. Current surfaces (A4 re-probe)

| Surface | State |
|---|---|
| Authorized BD | PROD `bpmpkzwnrbmuqnhgdscf` (CredMan) |
| Hub live | stamp **310.1-C1** · `3101-c1-20261202_192622` · JS SHA `5E1FD22A…` · PROD host present (residual TEST **strings** in gate — verify dial) |
| Seller TCL `JRK7AINR9DIJEQ8P` | APK **3101** |
| Buyer TCL `a698f0de` | APK **3101** (was 3001) |
| Stripe | TEST mode inside PROD · CredMan test secret present · no commercial DPD · ship_by OFF |
| Supabase TEST `fxdkn…` | Still **ACTIVE** project — pause **awaits owner** |

---

## 3. Matrix placar (disk — unchanged)

| | |
|---|---:|
| Total | **927** |
| Approved | **814** |
| FAIL | 51 |
| PARTIAL | 45 |
| BLOCKED | 16 |
| Owner ADIADO | 1 (`RT-A4-2954-001-FLEABER-COM-SSL`) |
| % | **87.8%** |
| Lines closed mission 310.1 | **0** |

Do **not** restart the matrix. Do **not** write C1 evidence as PASS_ATUAL without your own probe.  
Executable eligibility table: `A4_MATRIX_EXECUTABLE_FAILS_TABLE.md`.

---

## 4. The 20 suspended screen retests

**After 310.1:** App+Hub+both devices on PROD → eligible to **schedule** (except **#60**).  
**Not auto-cleared.** Keep prior states until you pass them.

| Bucket | IDs |
|---|---|
| Ficha/login (4) | `F-A3-303-HUB-PRODUCT-NOT-FOUND-ANON` · `RT-D01-0201-HAP-0009` · `RT-D14-0402-HAP-0454` · `RT-D14-0403-HAP-0456` |
| Rifa/handle (4) | `TIPS-RIFA-E2E` (**#60 — do not run**) · `GAP-A4-2972-RAFFLE-01` · `RT-A3-299-TIPS-RAFFLE` · `RT-A3-2972-GAP-PUSH-TIPS-RAFFLE` |
| Stock titular (3) | `F-A4-301-003` · `F-A4-301-004` · `RT-F-A4-297-001` |
| Edge/pagamento/carteira (9) | `STRIPE-RETURN-AUTH-CHAT` · `RT-A2-297-002-STRIPE-SUCCESS-404` · `RT-SUCCESS-URL` · `RT-C3-297-002-CHECKOUT-RETURN-CT` · `F-A4-301-009` · `IBAN-CONNECT-TEST` · `RT-A2-2973-CONNECT-SYNC-AFTER-ONBOARD` · `RT-A3-2972-GAP-WALLET-WITHDRAW` · `RT-A2-2973-TIP-STRIPE-PAY` |

---

## 5. Pedido humano #60

**Do not ask the owner to run #60** (tips+raffle E2E) until Master authorizes a window under Stripe TEST / DPD OFF.  
Devices+Hub coherence alone does **not** unlock #60.

---

## 6. Hard OPEN / safety flags

| ID | Flag |
|---|---|
| Supabase TEST suspend | **Awaits owner ack** (A1: SAFE_TO_PAUSE_AFTER_OWNER_ACK; not executed) |
| QA wallets 128.45 + 14.15 | `risk_status=under_review` — do not clear casually |
| Stripe TEST orphan PIs ~205.70 | Documented; no mass refund / no BD invent |
| Order `48fbe3f2` | Now `cancelado_reembolsado` (A2) — **do not** invent receipt confirm; verify read-only if needed |
| Hub residual TEST strings | Verify runtime auth host = `bpmp…` |
| Main `deploy/fleaber_pt` | May be stale vs live — trust live / A3 stage SHA |
| Product git tip merge | Ensure delivery line includes A1 `3c3c99e` gate |

---

## 7. Suggested C3 first probes (order)

1. Runtime host dial seller+buyer+Hub → `bpmp…` only for API  
2. Guest Hub product card (was false causality on TEST)  
3. Sample of the 20 (not all) — **skip #60**  
4. Finance read-only: holds + `48fbe3f2` status  
5. Stripe return / Connect sample under TEST  
6. **No commercial GO claim**

---

## 8. Pack index (high level)

- Peer reports A1 / A2 / A3 / A4 P1 + P2 review + fails table  
- A1/A2/A3 provas (no APK binary; SHA only)  
- This handoff  
- Matrix export FAIL/PARTIAL/BLOCKED (reference only)

**NO-GO.**
