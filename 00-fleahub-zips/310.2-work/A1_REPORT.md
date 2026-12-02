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
| `OM-A1-3102-ALLOW-DESTRUCTIVE` | `-AllowDestructiveStaging` | **REMOVED** — deploy script PROD-only; TEST deploy always refused |
| `OM-A1-3102-BACKUP-FULL` | Integral recoverable backup | **PASS** — schema + data COPY×110 (~323 MB) + roles + **EF TypeScript sources** + **Storage object files** + **DATA restore row-count proof** |
| `OM-A1-3102-ZERO-DEPS` | PROD↔TEST runtime deps | **PASS** for delivery path; archaeology tool/ packs documented residual strings |
| `OM-A1-3102-PIPELINES` | Mainline + CI gate | **LANDED on PR branch** — `.github/workflows/supabase-prod-only-gate.yml` + unit gates (CI `refuse-test-project` success) |
| `OM-A1-3102-SUSPEND` / **FSA-30** | Pause TEST | **HOLD / WAITING owner OK** — pause API **400 paid-plan**; need Free-org transfer then pause; **blocked** until C1 relays owner OK |

GO comercial: **NO-GO**.

---

## 1. Backup completeness (proved BEFORE pause attempt)

### 1.1 Artifacts (offline)

| Artifact | Offline path | Notes |
|---|---|---|
| Schema SQL | `_offline_backups\310.2-test-fxdk\fxdk_schema_*.sql` (~1.19 MB) | DDL |
| Data SQL | `fxdk_data_*.sql` (~323 MB, **110 COPY** incl. `auth.users`) | Quoted `COPY "schema"."table"` |
| Roles SQL | `fxdk_roles_*.sql` | Cluster roles dump |
| Edge Function **sources** | `edge_functions_ts_source\` via `supabase functions download --use-api` | **29** files look like TypeScript (not inventory-only). ESZIP bundles kept separately under `edge_functions_eszip_bundles\` |
| Storage **objects** | `storage_objects\` | **250 files / 163 513 971 bytes** (`chat_media` + `fleaber_private`) |
| Manifests | `fxdk_backup_manifest_3102.json`, `fxdk_ef_ts_source_manifest.json`, `fxdk_storage_objects_manifest.json` | SHA256s |

### 1.2 DATA restore proof (not schema-only)

Disposable `postgres:17` loaded quoted COPY sample blocks as loose text tables. `SELECT count(*)` **matched dump-parsed rows**:

| Table | Dump rows | Restored |
|---|---:|---:|
| `auth.users` | 683 | 683 |
| `public.profiles` | 683 | 683 |
| `public.products` | 5369 | 5369 |
| `public.orders` | 4269 | 4269 |
| `public.lives` | 1694 | 1694 |
| `storage.objects` | 252 | 252 |
| `storage.buckets` | 2 | 2 |

**Prova:** `A1/provas/A1_3102_RESTORE_PROOF_DATA.json` (also mirrored in `A1_3102_RESTORE_PROOF.json`).

### 1.3 Storage + EF provas

- `A1_3102_STORAGE_OBJECTS_MANIFEST.json` — 250 objects saved  
- `A1_3102_EF_TS_SOURCE_MANIFEST.json` — TypeScript source download  
- `A1_3102_EF_SOURCE_MANIFEST.json` — earlier ESZIP/API body hashes (retained)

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
| `GET /auth/v1/health` PROD (real anon) | **200** GoTrue (`A1_3102_PROD_STILL_WORKS.json`) |
| Delivery client default | PROD |
| Deploy to TEST | Refused |
| Residual `fxdk` strings | Historical `tool/*` probes / lab packs — not delivery dial |
| Prova | `A1_3102_ZERO_DEPS.json` |

Stripe TEST CredMan (`FleaberStripeSecretTest` / `FleaberStripeWebhookTest`) **kept** — aim = Stripe TEST **inside PROD**.

---

## 4. Suspend — FSA-30 HOLD (pause blocker)

| Field | Value |
|---|---|
| Tracker | **FSA-30** — **STILL OPEN** / WAITING owner OK (docs PR #23 ≠ completion) |
| TEST status now | `ACTIVE_HEALTHY` |
| Backup validated before pause attempt | **Yes** (data restore + storage files + EF TS sources) |
| Pause executed | **No** |
| Transfer executed | **No** |
| Delete | **No** |
| Pause API | `POST /v1/projects/fxdknzrqjenzqcvnwqqq/pause` → **HTTP 400** |
| Pause body | `Projects on a paid plan cannot be paused. Downgrade the organization to the Free Plan first and try again.` |
| Org (current) | `hkqwxfyerfrxwekihxjz` **plan=pro** |
| Free org (same Owner) | `nuzxwipqmkkqqviocodj` **plan=free** |
| C1 instruction | **HOLD** — do not transfer/pause without C1 relay of owner OK. Idle OK until then. |
| Ask (via C1) | Authorize **TRANSFER** TEST → free org **then PAUSE** (not delete)? Transfer removes paid add-ons. |
| Provas | `A1_3102_PAUSE_BLOCKER.json`, `A1_3102_SUSPEND_EVAL.json` |

Old apps can **still** reach TEST until pause succeeds after owner OK.

---

## 5. Handoff / merge

| Item | Status |
|---|---|
| Merge PR #20 → `master` | **DONE** 2026-12-02 21:27 Europe/Lisbon — merge commit `7a88de5` (async merge after unstack + retarget). Prova `A1_3102_PR20_MERGE.json` |
| GitHub stack #22 | Dissolved to allow master retarget (also unstacked A3 PR #21 — A3 must retarget/restack) |
| Owner OK for transfer+pause | **HOLD** — waiting C1 relay |
| After owner OK: transfer → pause → unreachable proof | A1 follow-up |
| Matrix / C3 PASS | **Not claimed** — NO-GO |

---

## Anti-regression

- BATATA: no live player / Arena / Mux / Create sheet edits  
- Financial holds / `48fbe3f2` untouched  
- Secrets not in ZIPs; dumps + storage blobs offline only  
- Stripe TEST CredMan retained for PROD Stripe-TEST mode  
- No org transfer / pause without explicit owner OK  
