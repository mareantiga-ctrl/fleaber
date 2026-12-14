# QA authorized accounts — Missão 321 (removable before launch)

**Europe/Lisbon:** 2026-12-14 ~17:25  
**Table:** `public.qa_authorized_accounts`  
**Helper:** `batata_is_qa_account(uuid)`  
**Flags:** Stripe TEST · DPD OFF · real fiscal emit OFF · NO-GO  

## Rules

- Validations stay **global**. Softening only if `enabled` row exists.
- **mareta REAL** = `dfa9ffb9-80d5-4f31-8fff-d96484aed9da` (`maretasolitaria@gmail.com`) — **never** on allowlist; full L4/L5 + fiscal for Owner+C3.
- Remove/disable rows (or drop table) before commercial launch.

## Scenarios (12 Owner QA)

| Label | Kind | Scenario | can_sell |
|-------|------|----------|----------|
| C3 Vendedor A/B | particular | ready | true |
| H10 / Claudia / QA276 V1/V2 / vendedora-prod | particular | ready | true |
| QA1198 Particular | particular | ready | true |
| QA1198 Profissional | professional verified (QA) | ready | true |
| Mariana prod (QA pool) | professional verified (QA) | ready | true |
| QA1198 Pendente | professional pending | **pro_pending** | **false** (restriction) |
| QA276 Comprador 2 | buyer_only | **buyer_only** | **false** (restriction) |

## Restrictions still enforced (even for QA)

- `pro_pending` → sell blocked (demo KYC gate)
- `buyer_only` → sell blocked
- mareta REAL → no bypass
- Moloni real emit stays OFF for everyone
- Stripe TEST / DPD OFF unchanged
