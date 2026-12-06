# INTEGRITY_MANIFEST — Missão 311 (A2 TRUNCATE revoke slice)

**Momento:** encerramento A2 (TRUNCATE only)  
**Data (UTC):** 2026-12-06T10:28Z  
**Autor:** A2

## Baseline

| Campo | Valor |
|---|---|
| Missão | 311 fecho definitivo |
| Âmbito A2 | REVOKE TRUNCATE anon on user_blocks / user_reports |
| Baseline branch | `cursor/a3-311-reg-stock-nahandle-36d9` |

## Git

| Campo | Valor |
|---|---|
| Branch | `cursor/a2-311-revoke-anon-truncate-2d16` |
| Commit efectivo | (filled after push) |
| Untracked relevantes | A2 migration + provas + scripts only for this PR |

## Backend

| Item | Valor |
|---|---|
| PROD | `bpmpkzwnrbmuqnhgdscf` |
| TEST | **not touched** `fxdknzrqjenzqcvnwqqq` |
| Migração | `20261206103000_a2_311_revoke_anon_truncate_user_moderation_batata.sql` applied via CredMan |
| Effect | anon/authenticated TRUNCATE=false on both tables; SET ROLE truncate → 42501 |
| schema_migrations | table not present/accessible on this PROD path — effect proven by privilege + behavioral SQL |

## Builds

| Artefacto | Notas |
|---|---|
| APK | **not baked** (A2 scope) |
| Hub | **not published** (A2 scope) |

## Flags

Stripe TEST · DPD comercial OFF · ship_by OFF · NO-GO

## Findings abertos (fora A2)

- products.state NULL (A1)
- no-handle / device (A3)
- cumulative ZIP E01 (A4)
