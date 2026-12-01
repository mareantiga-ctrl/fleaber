# Regressões / overclaims C1 — C3-239

| Claim C1 | Runtime C3 | Classificação |
|----------|------------|---------------|
| M-C-010 hand≠pickup FIXED_PROD | Helpers+quote PASS; **begin mão FAIL** | **REGRESSÃO / FIXED incompleto** |
| M-C-006 pickup≠€0 FIXED | `pickup_point_required` PASS | **OK** (era FAIL no Gate A5-235) |
| M-D-001 finalize refund heal | Refund → `cancelado` + ts PASS | **OK** (melhoria vs 235) |
| M-B-004 cron unsched 8/9 | Confirmado | **OK** |
| M-B-003 zombies 0 | expired=0; inflight audits notados | **OK** com caveat snapshot |
| audit FIXED / missing_guc=0 | SubA PASS | **OK** |
| Stripe e2e 18/18 = prontidão | Núcleo PASS; gaps tip/delta/DPD/flags; **não** cobre mão nem A5 UI | **Overclaim se usado como GO** |
| mig≤93200 em PROD | Funções sim; ledger schema_migrations **não** | **Prova formal fraca** |
| A5 PARTIAL (Hub Encomendas OK) | Device sheet OK; Stripe UI incompleto; Hub stamp OK | **Ainda PARTIAL** |
