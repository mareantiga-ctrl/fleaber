# Subagente — Money / SECURITY DEFINER (cego)

**Fonte:** explore agent money hunt + confirmação runtime local.  
**Âmbito:** migrations 93300–93600 conhecidas como fixes; caça a residuais.

## Candidatos → destino 243

| Code ID | Sev | Runtime |
|---------|-----|---------|
| C243-CODE-001 free DPD via modality=hand | P0 | **CONFIRMADO** = C243-F-019/020 |
| C243-CODE-002 dpd_service=hand | P0 | **CONFIRMADO** (mesmo root) |
| C243-CODE-003 set_order_delivery_hand | P1 | **CONFIRMADO** atenuado P2 = F-002 |
| C243-CODE-004 wide UPDATE RLS | P2 | parcial via F-026 |
| C243-CODE-005 multi-line stamp | P2 | NOT_TESTED (stock) F-021 |
| C243-CODE-006 qty during hold | P1 | NOT_TESTED F-022 |
| C243-CODE-007 bundle weight underdeclare | P2 | código only |
| C243-CODE-008 withdrawal abuse | P3 | policy |
| C243-CODE-009 auth-recover rate limit | P3 | código |

## Fixes 933–936 observados (código, fase cega)

- 93300: hand não grava dpd_service='hand'; seal null hand  
- 93400: bundle catalog coerce  
- 93500: expire CS evidence  
- 93600: cron jobname aliases  

**Nota:** 93300 **não** fecha o early-return de quote em `91200` quando `p_delivery` força hand sob método DPD.
