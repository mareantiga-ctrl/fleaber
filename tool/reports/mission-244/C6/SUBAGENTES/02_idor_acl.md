# Subagente — IDOR / ACL (cego)

**Fonte:** explore IDOR + scripts `prod_hunt_243d/e`.

| Code ID | Sev | Runtime |
|---------|-----|---------|
| C243-IDOR-001 seller delivery PATCH | High→P2 | **FAIL** F-026 |
| C243-IDOR-002 guest revoke | Med | **FAIL** F-024 (design bearer) |
| C243-IDOR-003 profiles PII | Crit if open | **PASS** F-023b (1ª leitura F-023 falso positivo) |
| C243-IDOR-004 grant-only money RPCs | High if leaked | **PASS** F-025 anonymize denied |
| C243-IDOR-005 chat preview spoof | Med→P3 | **FAIL** F-027 |
| C243-IDOR-006 chat_messages UPDATE meta | Low | NOT_TESTED |
| C243-IDOR-007 Hub tip/discovery | Med | **PASS** F-028 (sem cols PII) |
| C243-IDOR-008 wide orders UPDATE | Med | parcial F-026 |

Admin ACL batch: F-013 PASS (`not_admin` / `Acesso negado`).
