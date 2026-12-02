# A1_REPORT — Mission 310.2 (Isolamento definitivo TEST)

**Agent:** A1 · **Branch:** `cursor/a1-3102-test-isolation-7c92`  
**When:** 2026-12-02 Europe/Lisbon  
**Authorized BD:** PRODUCTION `bpmpkzwnrbmuqnhgdscf`  
**TEST:** `fxdknzrqjenzqcvnwqqq` — **FORBIDDEN** for delivery  
**Policy:** **NO-GO** · Stripe TEST ≠ Supabase TEST · no C3 · no delete TEST · no Stripe LIVE  

Maps A4 Phase1 FIX_NOW IDs (`A4_PHASE1_DISTRIBUTION.md`).

Provas: `00-fleahub-zips/310.2-work/A1/provas/`  
Offline backup (secrets, not in git/ZIP): `C:\Users\Casa\Desktop\Fleaber\_offline_backups\310.2-test-fxdk\`

---

## Veredictos (A4 FIX_NOW)

| ID | Tema | Veredicto |
|---|---|---|
| `OM-A1-3102-SOURCE-TEST` | Hardcoded TEST in `supabase.dart` | **FIXED** — fail-closed PROD default even in debug; TEST URL always refused |
| `OM-A1-3102-ALLOW-STAGING-OPS` | `FLEABER_ALLOW_STAGING_OPS` bypass | **REMOVED** — `loadLiveOpsStagingEnv` always throws |
| `OM-A1-3102-ALLOW-DESTRUCTIVE` | `-AllowDestructiveStaging` | **REMOVED** — deploy script PROD-only; TEST refused permanently |
| `OM-A1-3102-BACKUP-FULL` | Integral recoverable backup | **PASS** — schema + data (COPY×110, ~323 MB) + roles + 22 edge fns + 2 storage buckets + restore drill |
| `OM-A1-3102-ZERO-DEPS` | PROD↔TEST runtime deps | **PASS** for delivery path; archaeology tool/ packs documented residual strings |
| `OM-A1-3102-PIPELINES` | Mainline + CI gate | **LANDED on PR branch** — `.github/workflows/supabase-prod-only-gate.yml` + unit gates |
| `OM-A1-3102-SUSPEND` | Pause TEST | **WAITING OWNER ACK** — backup validated; **not paused**; **not deleted** |

GO comercial: **NO-GO**.

---

## 1. Backup (recoverable)

| Artifact | Offline path | Notes |
|---|---|---|
| Schema SQL | `_offline_backups\310.2-test-fxdk\fxdk_schema_*.sql` (~1.19 MB, 799 CREATE) | DDL |
| Data SQL | `fxdk_data_*.sql` (~323 MB, **110 COPY** incl. `auth.users`) | Not CREATE-only |
| Roles SQL | `fxdk_roles_*.sql` | Cluster roles dump |
| Edge functions | `fxdk_edge_functions.json` + names (22 ACTIVE) | Inventory + hashes |
| Storage | `fxdk_storage_buckets.json` (`chat_media`, `fleaber_private`) | Management API |
| Manifest | `fxdk_backup_manifest_3102.json` + prova `A1_3102_BACKUP_MANIFEST.json` | SHA256s |
| Restore proof | `A1_3102_RESTORE_PROOF.json` | Vanilla `postgres:17`: **52 public tables** after schema load; data dump has real COPY rows |

**Recoverability:** schema restored into disposable Docker Postgres (52 public tables). Data dump is full `COPY` (incl. auth), not schema-only. Full reload onto a Supabase-shaped target needs supabase roles/extensions (documented).

---

## 2. Fail-closed code

| File | Change |
|---|---|
| `lib/backend/supabase/supabase.dart` | PROD defaults; refuse TEST URL always (debug included); refuse `staging` env |
| `lib/backend/supabase/fleaber_supabase_env.dart` | PROD-only resolver; staging release path throws |
| `lib/hub/seo/hub_seo_policy.dart` | Forbidden-TEST naming; noindex if TEST URL |
| `tool/deploy_edge_functions_safe.ps1` | **No** `AllowDestructiveStaging`; TEST deploy always refused |
| `tool/live_ops_staging_client.dart` | `FLEABER_ALLOW_STAGING_OPS` removed; loader always throws |
| `tool/live_ops_staging_env.example` | Documents removal |
| `tool/fleaber_ps_extension/studio_config.staging.js` | Quarantined — points away from TEST |
| `test/fleaber_supabase_env_gate_test.dart` | 10 tests — **PASS** |
| `test/fleaber_supabase_env_test.dart` | 8 tests — **PASS** |
| `.github/workflows/supabase-prod-only-gate.yml` | CI refuse TEST defaults / flags |

Unit proof: `A1/provas/A1_3102_NEG_UNIT_GATE.log` (**18 passed**).  
Deploy negatives: `A1_3102_NEG_DEPLOY_TEST_REFUSED.log`, `A1_3102_NEG_DEPLOY_EMPTY_REF.log`.

---

## 3. Zero deps / PROD still works

| Probe | Result |
|---|---|
| CLI linked ref | `bpmpkzwnrbmuqnhgdscf` |
| `GET /auth/v1/health` PROD | **200** GoTrue (`A1_3102_PROD_STILL_WORKS.json`) |
| Delivery client default | PROD |
| Deploy to TEST | Refused |
| Residual `fxdk` strings | Historical `tool/*` probes / lab packs — not delivery dial |
| Prova | `A1_3102_ZERO_DEPS.json` |

Stripe TEST CredMan (`FleaberStripeSecretTest` / `FleaberStripeWebhookTest`) **kept** — aim = Stripe TEST **inside PROD**.

---

## 4. Suspend — STOP for authorization

| Field | Value |
|---|---|
| TEST status now | `ACTIVE_HEALTHY` |
| Backup validated | **Yes** |
| Pause executed | **No** |
| Delete | **No** |
| Ask | **C1 / owner: authorize pause of `fxdknzrqjenzqcvnwqqq`?** After ack, A1 will `pause_project` (not delete) and prove old apps cannot reach TEST. |
| Prova | `A1_3102_SUSPEND_EVAL.json` |

---

## 5. Handoff

| Item | Owner |
|---|---|
| Merge this PR into delivery tip before A3 bake 3102 | C1 |
| Authorize TEST pause | Owner / C1 |
| After ack: pause + unreachable proof | A1 follow-up |
| Matrix / C3 PASS | **Not claimed** — NO-GO |

---

## Anti-regression

- BATATA: no live player / Arena / Mux / Create sheet edits  
- Financial holds / `48fbe3f2` untouched  
- Secrets not in ZIPs; dumps offline only  
- Stripe TEST CredMan retained for PROD Stripe-TEST mode  
