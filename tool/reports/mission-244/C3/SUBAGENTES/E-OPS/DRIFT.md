# DRIFT — migrações 93300–93600 (C3-243 E-OPS)

- At: `2026-11-12T15:42:36Z` (probe) / refine `15:44–15:46Z`
- Project: `bpmpkzwnrbmuqnhgdscf`
- Ledger SQL app migrations: **não legível** via `supabase_migrations.schema_migrations` (relação inexistente)
- `auth.schema_migrations` existe mas é **GoTrue** (coluna só `version`); sample max `20260831180000`; **sem** entradas `20261112093300`–`93600` (hit `20221020193600` via LIKE é falso positivo)

## Local files

- `20261112093300_c1_242_hand_dpd_service_null_batata.sql` found=True sha256=`34542d50a1b81d46…`
- `20261112093400_c1_242_bundle_insert_catalog_coerce_batata.sql` found=True sha256=`465ee0ea05dec68a…`
- `20261112093500_c1_242_expire_orders_cs_evidence_batata.sql` found=True sha256=`daa482dde51390ae…`
- `20261112093600_c1_242_verify_cron_jobname_aliases_batata.sql` found=True sha256=`5f0dbd749cb9a526…`

## PROD fingerprint match (funções/constraints)

| Version | Local | PROD FP | Sinal |
|---------|-------|---------|-------|
| 93300 | yes | **yes** | `batata_set_order_delivery_hand` + seal com `dpd_service = null` |
| 93400 | yes | **yes** | `batata_product_bundles_guard_write` INSERT + `catalog_subtotal` |
| 93500 | yes | **yes** | `batata_expire_stale_commerce_checkouts` com `cs_%` em orders + gate `postgres` |
| 93600 | yes | **yes** | `batata_verify_cron_jobs` aliases `reconcile_stale_checkouts` / `batata_invoke_*` |

## Verdict

- Matrix E04: **PASS COM AVISO**
- Motivo do aviso: fingerprints PROD batem certo com o SQL local, mas **não** há prova de ledger `schema_migrations` para 93300–93600 (tabela app ausente / inacessível).
- Plano de fecho para PASS integral: expor/consultar ledger de migrações app (ou dump management API) e confirmar versions `20261112093300`–`93600` registadas.

Provas: `PROVAS/06_local_migrations_93300_93600.json`, `PROVAS/07_prod_migration_fingerprints_93300_93600.json`, `PROVAS/13_auth_schema_migrations.json`
