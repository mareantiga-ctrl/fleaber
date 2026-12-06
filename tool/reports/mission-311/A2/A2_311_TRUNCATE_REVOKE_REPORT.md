# A2 Mission 311 — Revoke anon TRUNCATE (user_blocks / user_reports)

**When:** 2026-12-06 ~10:28 UTC (Europe/Lisbon winter = same clock)  
**PROD:** `bpmpkzwnrbmuqnhgdscf`  
**TEST:** `fxdknzrqjenzqcvnwqqq` **not touched**  
**Flags:** Stripe TEST · DPD OFF · NO-GO comercial · no APK bake

## Verdict

**FIXED_IN_PROD** — `anon` (and `authenticated`) no longer have `TRUNCATE` / `TRIGGER` / `REFERENCES` on `public.user_blocks` and `public.user_reports`. Behavioral `SET ROLE` + `TRUNCATE` returns SQLSTATE `42501` permission denied (txn rolled back).

## Root cause

Tables created in `20261130140000_c1_302_user_moderation_blocks_reports_batata.sql` **after** the bulk client-role TRUNCATE revoke (`20261112090300`). Default / residual grants left `TRUNCATE|TRIGGER|REFERENCES` on `anon` and `authenticated`.

Baseline scan: only these two public tables still had `anon` TRUNCATE.

## Migration

- Repo: `supabase/migrations/20261206103000_a2_311_revoke_anon_truncate_user_moderation_batata.sql`
- Applied PROD via CredMan `FleaberProdPostgres` (pooler `:6543`)
- `supabase_migrations.schema_migrations` **not present** on this PROD path (only auth/realtime/storage migration tables) — effect proven by catalog + behavioral SQL

Also revoked related grants C3-adjacent: `TRIGGER` + `REFERENCES` from `anon`/`authenticated` (same defense-in-depth pattern as prior 296/security batches). Intentional DML kept: authenticated `SELECT/INSERT/DELETE` on blocks; `SELECT/INSERT` on reports; `service_role` ALL.

## Proofs

| File | What |
|---|---|
| `provas/A2_311_TRUNCATE_GRANTS_BASELINE.json` | Before: anon truncate=true on both |
| `provas/A2_311_TRUNCATE_REVOKE_POST_APPLY.json` | After catalog matrix + 0 anon truncate public tables |
| `provas/A2_311_TRUNCATE_DENIED_PROOF.json` | SET ROLE anon/authenticated → permission denied 42501 |
| `provas/A2_311_TRUNCATE_SCHEMA_MIGRATIONS.json` | migration-table inventory (no supabase_migrations schema) |

## Scripts

- `A2/_scripts/a2_311_probe_truncate_grants.py`
- `A2/_scripts/a2_311_apply_truncate_revoke.py`
- `A2/_scripts/a2_311_prove_truncate_denied.py`
- `A2/_scripts/a2_311_find_migration_table.py`

## Out of scope

- products.state NULL (A1)
- no-handle / devices / APK (A3)
- cumulative ZIP `311-C1-E01` packaging (A4) — A2 ships evidence ZIP for fold-in
