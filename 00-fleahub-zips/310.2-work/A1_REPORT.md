# A1_REPORT — Mission 310.2 (Isolamento definitivo TEST)

**Agent:** A1 · **Branch:** `cursor/a1-3102-postmerge-docs-7c92` (code landed via PR #20 → `master` `7a88de5`)  
**When:** 2026-12-03 Europe/Lisbon (GO DEFINITIVO execute)  
**Authorized BD:** PRODUCTION `bpmpkzwnrbmuqnhgdscf`  
**TEST:** `fxdknzrqjenzqcvnwqqq` — **INACTIVE** on Free org `nuzxwipqmkkqqviocodj` (paused; not deleted)  
**Policy:** **NO-GO** · Stripe TEST ≠ Supabase TEST · no C3 · no delete TEST · no Stripe LIVE · no #60  

Maps A4 Phase1 FIX_NOW IDs (`A4_PHASE1_DISTRIBUTION.md`).

Provas: `00-fleahub-zips/310.2-work/A1/provas/`  
Offline backup (secrets, not in git/ZIP): `C:\Users\Casa\Desktop\Fleaber\_offline_backups\310.2-test-fxdk\` — **kept**

---

## Veredictos (A4 FIX_NOW)

| ID | Tema | Veredicto |
|---|---|---|
| `OM-A1-3102-SOURCE-TEST` | Hardcoded TEST in `supabase.dart` | **FIXED** — fail-closed PROD default even in debug; TEST URL always refused |
| `OM-A1-3102-ALLOW-STAGING-OPS` | `FLEABER_ALLOW_STAGING_OPS` bypass | **REMOVED** — `loadLiveOpsStagingEnv` always throws |
| `OM-A1-3102-ALLOW-DESTRUCTIVE` | `-AllowDestructiveStaging` | **REMOVED** — deploy script PROD-only; TEST deploy always refused |
| `OM-A1-3102-BACKUP-FULL` | Integral recoverable backup | **PASS** — schema + data COPY×110 (~323 MB) + roles + **EF TypeScript sources** + **Storage object files** + **DATA restore row-count proof** |
| `OM-A1-3102-ZERO-DEPS` | PROD↔TEST runtime deps | **PASS** for delivery path; archaeology tool/ packs documented residual strings |
| `OM-A1-3102-PIPELINES` | Mainline + CI gate | **LANDED** — PR #20 merge `7a88de5`; `.github/workflows/supabase-prod-only-gate.yml` + unit gates |
| `OM-A1-3102-SUSPEND` / **FSA-30** | Pause TEST | **DONE** — Biscateiro Test temp-paused → TEST transferred Pro→Free → TEST paused `INACTIVE`; auth/rest/functions **540**; no auto-reactivation; PROD healthy; phones+Hub PROD-only dial |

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

## 4. Suspend — FSA-30 GO DEFINITIVO **DONE**

Owner authorized (2026-12-03 Europe/Lisbon): temp-pause **Biscateiro Test** only, then transfer+pause Fleaber TEST.

| Step | Result | Prova |
|---|---|---|
| 1. Pause Biscateiro Test `nwhmxvndnhufzsclkuwl` | `ACTIVE_HEALTHY` → **`INACTIVE`**; not deleted; **biscates** untouched `ACTIVE_HEALTHY` | `A1_3102_BISCATEIRO_PAUSE_PROOF.json` |
| 2. TRANSFER TEST `fxdk…` Pro `hkqw…` → Free `nuzx…` | Transfer HTTP OK; org=`nuzxwipqmkkqqviocodj`; PROD never transferred | `A1_3102_TRANSFER_PREVIEW.json`, `A1_3102_TRANSFER_PROOF.json` |
| 3. PAUSE TEST | pre=`ACTIVE_HEALTHY` → post=**`INACTIVE`**; not deleted | `A1_3102_PAUSE_PROOF.json`, `A1_3102_SUSPEND_EVAL.json` |
| 4. Unreachable / no auto-reactivation | auth/rest/functions **540**; still **540** after traffic probe | same |
| 5. PROD healthy | auth health **200** GoTrue; org stays Pro `hkqw…` | `A1_3102_PROD_STILL_WORKS.json` |
| 6. Phones + Hub PROD-only | both devices `pt.fleaber.app` v3102; Hub SEO dials PROD; code refuse TEST; live TEST API 540 | `A1_3102_ISOLATION_DEVICES_HUB.json` |

| Field | Value |
|---|---|
| Tracker | **FSA-30** — execute complete; awaiting coordinator close |
| TEST now | **`INACTIVE`** on Free `nuzxwipqmkkqqviocodj` |
| PROD | `bpmpkzwnrbmuqnhgdscf` — healthy; never pause/transfer/delete |
| Biscateiro Test | **`INACTIVE`** (temporary slot); owner may unpause later |
| biscates | **`ACTIVE_HEALTHY`** (untouched) |
| Delete | **No** (TEST, Biscateiro, backups all kept) |
| Offline backups | **Kept** under `_offline_backups\310.2-test-fxdk\` |
| Free ACTIVE after | `biscates` + (slot freed; TEST paused so not counting as ACTIVE) |

APK note: both phones’ `libapp.so` contain PROD **and** TEST string constants (TEST = forbidden gate constant). Runtime dial + Hub SEO = PROD; live TEST endpoints return **540**.

---

## 5. Handoff / merge

| Item | Status |
|---|---|
| Merge PR #20 → `master` | **DONE** 2026-12-02 21:27 Europe/Lisbon — merge commit `7a88de5`. Prova `A1_3102_PR20_MERGE.json` |
| Docs post-GO | This report + provas on `cursor/a1-3102-postmerge-docs-7c92` |
| Owner OK transfer+pause | **USED** — Biscateiro Test then TEST |
| Matrix / C3 PASS | **Not claimed** — NO-GO |
| Stripe LIVE / #60 | **OFF / not opened** |

---

## Anti-regression

- BATATA: no live player / Arena / Mux / Create sheet edits  
- Financial holds / `48fbe3f2` untouched  
- Secrets not in ZIPs; dumps + storage blobs offline only  
- Stripe TEST CredMan retained for PROD Stripe-TEST mode  
- Offline backups **not** deleted  
- PROD never paused/transferred/deleted  

