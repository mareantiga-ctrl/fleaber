# AUDIT_HANDOFF — Mission 307.1 → C3 (other Cursor)

**From:** A4 pack lead · C1  
**To:** C3 — **do not contact / do not mobilize from this run**  
**NO-GO** · Stripe TEST · DPD comercial OFF  
**Updated:** 2026-12-01 ~19:45 Europe/Lisbon · no secrets  
**Pack:** FINAL after A1+A2+A3 intake (see ZIP + `.sha256`)

## Agent intake (relaunch)

| Agent | Status | Evidence |
|-------|--------|----------|
| **A1** | Done + guest follow-up (PR [#7](https://github.com/mareantiga-ctrl/fleaber/pull/7)) | Dispute/cancel mig + CPI · **guest settle PASS** order `65a3bde8-…` **3.28 €** TEST · Stripe return→Mensagens **Corrigido aguarda Hub/C3** |
| **A2** | Done (PR [#6](https://github.com/mareantiga-ctrl/fleaber/pull/6)) | DPD mig OK · 19 hand→enviado · QA cycle PASS ×2 · backlog **0** |
| **A3** | Done report (`bc-c7400b28`) | Hub live **307.1-C1** / build **3071** · apex **200** · APK 3071 **build FAIL** · TCL still **3040** |
| **A4** | FINAL pack | Matrix 944 · omitted findings · this handoff |

## Denominators (use these)

| Item | Value |
|------|------:|
| Matriz cumulativa | **944** (proposta pack; on-disk data/ still 927 until C3 consolidates) |
| FAIL_ATUAL (proposta) | **62** |
| PARTIAL | **45** |
| BLOCKED | **16** |
| Worklist | **119** rows |
| Next owner/C3 manual | **#60 tips/rifas em directo** |
| PASS independente this fecho | **0** (guest settle = Verificação técnica / observed settle — not GO) |

## Guest Stripe TEST (A1)

| Check | Result |
|-------|--------|
| Order | `65a3bde8-222c-4440-b845-6dedffed9686` |
| Amount | **3.28 €** / 328¢ · livemode=false · CS complete/paid |
| Order BD | `pago` · guest_session set · stock sold (`qty=0`, `is_sold=true`) |
| Verdict settle | **PASS** (`A1_GUEST_PAY_MONITOR.json` / `A1_GUEST_PAY_DEEP_VERIFY.json`) |
| Return → Mensagens | Owner fail this cycle → code fix PR #7 · **Corrigido aguarda Hub/C3** (Hub stage-304 may lag App nav) |

## Ops reality check

| Check | Result |
|-------|--------|
| Hub `version.json` | mission **307.1** · build **3071** · stamp **307.1-C1** (stage-from-304) |
| Apex `/` | **200** |
| APK 3071 on TCL | **Not installed** — compile FAIL; device **3040** |
| Full flutter build web/apk | **Blocked** (product-tree residuals) |

## Before retest checklist

1. Retest guest Hosted Pay → must open Mensagens (`#/listaConversas?orderId=…`) after Hub/APK carry PR #7.  
2. DPD ordered cycle BD PASS ×2 — device Avaliar still open.  
3. Finish product-tree compile → APK **3071** → TCL.  
4. Hub **source** republish (stage lacks dirty nav Mensagens).  
5. Stock F-A4-301-003/004 still FAIL — do not PASS.  
6. Hand pago backlog **0**.

## Must retest (subset)

Guest ficha/settle (settle already observed) · **return→Mensagens** · conjuntos · abandon/cancel · resume · cancel notif · dispute · DPD phases · Avaliar · botões · FB Ver reservas vs Abrir saco · saco dual · App ⋮ · CP Hub · search · **#60 tips/rifas last**.

## Do not

Shrink matrix · mass financial force · treat stage-publish/mig as PASS independente · activate DPD comercial · mobilize C3 from this run · declare GO while APK 3071 missing.
