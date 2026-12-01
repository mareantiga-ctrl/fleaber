# 307.1 — PRs, blockers, next

## PRs

| # | Agent | URL / branch |
|---|-------|--------------|
| 1 | A4 (307) | https://github.com/mareantiga-ctrl/fleaber/pull/1 |
| 2 | A1 | https://github.com/mareantiga-ctrl/fleaber/pull/2 |
| 3 | A3 (307) | https://github.com/mareantiga-ctrl/fleaber/pull/3 |
| 4 | A2 (307) | https://github.com/mareantiga-ctrl/fleaber/pull/4 |
| 5 | A4 307.1 pack | https://github.com/mareantiga-ctrl/fleaber/pull/5 · `cursor/a4-3071-fecho-c303` |
| 6 | A2 307.1 replacement | https://github.com/mareantiga-ctrl/fleaber/pull/6 · `cursor/a2-3071-logistics-reverify-4254` |

## Explicit blockers remaining

1. Hub publish + apex 404 — **A3 gate**  
2. TCL APK 307.1 install evidence — **A3 gate**  
3. Stock F-A4-301-003/004 code fix  
4. Guest Stripe TEST full cycle (human Pay)  
5. Hub msg PII mask  
6. Device Avaliar CTA after DPD entregue (BD ready; C3)  
7. CPI smoke resume (A1 deploy claimed; weak log)

## Cleared this relaunch (not PASS independente)

- DPD mig columns/triggers on PROD (A2 re-verify)  
- 19 hand/`pago` → `enviado` individual RPC; backlog **0**  
- DPD QA ordered cycle PASS ×2 (BD + notifs)

## Next

A3 Hub/APK/TCL proofs → A4 FINAL ZIP + AUDIT refresh → then C3 (other Cursor) using handoff — **#60 tips/rifas last**. **Do not mobilize C3 from A4.**
