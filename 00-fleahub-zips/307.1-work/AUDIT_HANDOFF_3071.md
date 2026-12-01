# AUDIT_HANDOFF — Mission 307.1 → C3 (other Cursor)

**From:** A4 pack lead · C1  
**To:** C3 — **do not contact / do not mobilize from this run**  
**NO-GO** · Stripe TEST · DPD comercial OFF  
**Updated:** 2026-12-01 ~19:25 Europe/Lisbon · no secrets  
**Pack status:** interim ZIP `D9948D1A…` still current — **FINAL refresh gated on A3** Hub/APK/TCL

## Agent intake (relaunch)

| Agent | Status | Evidence |
|-------|--------|----------|
| **A1** | Done (prior) | `A1_REPORT.md` + `provas/A1_*` — dispute/cancel mig applied + CPI redeploy claimed |
| **A2** | Done (replacement `bc-8093a4cc`, PR [#6](https://github.com/mareantiga-ctrl/fleaber/pull/6)) | Fresh `A2_REPORT.md` (~19:22) · DPD mig re-verified · 19 hand→enviado individual · DPD QA cycle PASS ×2 (`99ddab35…`, `44bed8e6…`) · backlog **0** |
| **A3** | **Waiting** (`bc-c7400b28` RUNNING) | Pack-root `A3_REPORT.md` **missing** · Hub publish / APK 3071 / TCL proofs incomplete |
| **A4** | Holding FINAL | Matrix 944 proposta · omitted findings · this handoff |

## Denominators (use these)

| Item | Value |
|------|------:|
| Matriz cumulativa | **944** (proposta pack; on-disk data/ still 927 until C3 consolidates) |
| FAIL_ATUAL (proposta) | **62** |
| PARTIAL | **45** |
| BLOCKED | **16** |
| Worklist | **119** rows |
| Next owner/C3 manual | **#60 tips/rifas em directo** |

## Before retest checklist (ops)

1. CPI redeploy: A1 claimed OK (`A1_CPI_DEPLOY_OK.txt`) — smoke resume still needed.  
2. `dpd-tracking-sync`: A2 redeployed prior session; DPD mig/cols/triggers re-confirmed replacement.  
3. Hub publish >304-C1 + apex `/` not 404 — **awaiting A3**.  
4. APK pubspec **3071** on TCL — **awaiting A3**.  
5. Stock F-A4-301-003/004 still FAIL — do not PASS.  
6. Hand pago backlog: **0** after A2 individual RPC (E2E seller UI still C3).

## Must retest (subset)

Guest ficha/settle · conjuntos · abandon/cancel · resume · Stripe→Mensagens · cancel notif fresh · dispute upload · DPD phases ordered (BD PASS ×2 — device Avaliar still open) · Marcar enviado/Avaliar/Entregue · botões · FB Ver reservas vs Abrir saco · saco dual-count · App ⋮ · CP Hub · search after publish · **#60 tips/rifas in live last**.

## Do not

Shrink matrix · mass financial force · treat mig-applied as PASS · activate DPD comercial · mobilize C3 from this run.
