# AUDIT_HANDOFF — Mission 307.1 → C3 (other Cursor)

**From:** A4 pack lead · C1  
**To:** C3 — **do not contact / do not mobilize from this run**  
**NO-GO** · Stripe TEST · DPD comercial OFF  
**Updated:** 2026-12-01 ~20:06 Europe/Lisbon · no secrets  
**Pack:** FINAL refresh after A3 APK 3071 + Hub source+A1-return publish

## Agent intake (relaunch)

| Agent | Status | Evidence |
|-------|--------|----------|
| **A1** | Done + guest (PR [#7](https://github.com/mareantiga-ctrl/fleaber/pull/7)) | Mig/CPI · guest settle PASS `65a3bde8…` **3.28 €** · return→Mensagens code **in Hub stamp** · **Corrigido aguarda reteste C3** |
| **A2** | Done (PR [#6](https://github.com/mareantiga-ctrl/fleaber/pull/6)) | DPD mig OK · 19 hand→enviado · QA cycle PASS ×2 · backlog **0** |
| **A3** | Done (`bc-c7400b28`) | Hub **`3071-c1-src-a1return-…`** · apex **200** · **APK 3071 installed** TCL `JRK7AINR9DIJEQ8P` |
| **A4** | FINAL pack | Matrix 944 · this handoff · ZIP (APK binary omitted — too large; install proof in pack) |

## Denominators (use these)

| Item | Value |
|------|------:|
| Matriz cumulativa | **944** (proposta pack; on-disk data/ still 927 until C3 consolidates) |
| FAIL_ATUAL (proposta) | **62** |
| PARTIAL | **45** |
| BLOCKED | **16** |
| Worklist | **119** rows |
| Next owner/C3 manual | **#60 tips/rifas em directo** |
| PASS independente this fecho | **0** |

## Ops reality check (A4 live probe ~20:06 Lisbon)

| Check | Result |
|-------|--------|
| Hub `version.json` | mission **307.1** · build **3071** · fleaber_build **`3071-c1-src-a1return-20261201_200445`** · stamp **307.1-C1** |
| Apex `/` | **200** |
| APK on TCL | **versionCode 3071** · `pt.fleaber.app` · install Success (`APK_3071_TCL_INSTALL.txt`) |
| Guest settle | Observed PASS 3.28 € · return UX **awaits C3 retest** on published Hub+APK |

## Before retest checklist

1. Fresh guest Hosted Pay → Mensagens (`#/listaConversas?orderId=…`) on Hub **and** APK 3071.  
2. FB Ver reservas vs Abrir saco · saco dual · CP · perfil ⋮ · cycle CTAs on APK.  
3. DPD ordered cycle BD PASS ×2 — device Avaliar.  
4. Stock F-A4-301-003/004 still FAIL — do not PASS.  
5. Hand pago backlog **0**.  
6. **#60 tips/rifas in live last**.

## Must retest (subset)

Guest return→Mensagens · conjuntos · abandon/cancel · resume · cancel notif · dispute · DPD phases · Avaliar · botões · FB/saco · App ⋮ · CP Hub · search · **#60 tips/rifas last**.

## Do not

Shrink matrix · mass financial force · treat install/publish as PASS independente · activate DPD comercial · mobilize C3 from this run.
