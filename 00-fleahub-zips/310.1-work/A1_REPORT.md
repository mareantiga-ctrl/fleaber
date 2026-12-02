# A1_REPORT — Mission 310.1 (TEST DB definitive isolation + fail-closed)

**Agent:** A1 · **Branch:** `cursor/a1-3101-test-isolation-31da`  
**Base tip used:** `origin/cursor/a3-310-build-gate-2228` @ `bdaa627` (already carried Mission 310 dart-define gate)  
**When:** 2026-12-02 Europe/Lisbon  
**Authorized BD:** PRODUCTION `bpmpkzwnrbmuqnhgdscf`  
**TEST:** `fxdknzrqjenzqcvnwqqq` — **FORBIDDEN** for delivery  
**Policy:** **NO-GO** · Stripe TEST ≠ Supabase TEST · no C3 · no secrets in ZIPs · no delete TEST without owner  

A4 FAIL BACK (`A4_INDEPENDENT_PASS.md`) addressed: fail-closed landed on **mergeable** branch; staging.env quarantined; CLI ref retargeted; README/scripts purged of TEST deploy recipes.

Provas: `00-fleahub-zips/310.1-work/provas/`  
Continuity: `00-fleahub-zips/310.1-work/continuity/` (+ shared `307-work/continuity/` updated)

---

## Veredictos

| # | Tema | Veredicto |
|---|---|---|
| 0 | Inventory TEST refs | **PASS** (CSV + critical list) |
| 1 | Recoverable TEST schema backup + verify | **PASS** (offline dump ~1.19 MB, DDL present) |
| 2 | Revoke TEST from active envs | **PASS** (`live_ops_staging.env` quarantined; CLI `project-ref` → PROD) |
| 3 | Disable TEST webhook/deploy recipes | **PASS** (README PROD-only; `deploy_safe` refuses TEST w/o flag) |
| 4 | Evaluate suspend TEST | **DOCUMENTED** — recommend pause after owner ack; **not executed**; **no delete** |
| 5 | Fail-closed Flutter/Hub/EF/scripts | **PASS** on this branch (merge before A3 bake) |
| 6 | Negatives 1–7 proofs | **PASS** (1–2,4–5 unit/ops); **3/6/7 hand to A3** after merge+bake |
| 7 | PROD still works | **PASS** (auth/v1/health **200** on `bpmp…`) |
| — | CredMan Stripe TEST secrets | **KEPT** — aim = Stripe TEST mode for **PROD** webhook; ≠ Supabase TEST |
| — | GO comercial | **NO-GO** |

---

## 1. Inventory

| Surface | Finding |
|---|---|
| CLI `projects list` | PROD `bpmp…` ACTIVE · TEST `fxdkn…` ACTIVE · MCP account incomplete |
| Critical code refs | `supabase.dart`, `fleaber_supabase_env.dart`, deploy scripts, historical migrations |
| Active bypasses (A4) | staging.env+service_role · CLI ref TEST · README TEST deploy · product tip without gate |

CSVs: `provas/A1_3101_TEST_REF_INVENTORY.csv`, `A1_3101_TEST_REF_CRITICAL.csv`  
Note (A4 B12): string inventory ≠ runtime dial — used as input only.

---

## 2. Backup (recoverable, offline)

| Field | Value |
|---|---|
| Kind | `supabase db dump --project-ref fxdkn…` schema |
| Offline path | `C:\Users\Casa\Desktop\Fleaber\_offline_backups\310.1-test-fxdk\fxdk_schema_20261202_190616.sql` |
| Bytes | 1 188 742 |
| SHA256 | `BA38069703AE55B308C6AFDFA70FE454076C8A5FC7EE49E2853796A914D991A5` |
| Verify | CREATE statements present (`A1_3101_BACKUP_VERIFY.json`) |
| In `00-fleahub-zips` / git | **No** |

---

## 3. Revoke / quarantine / CLI

| Action | Result |
|---|---|
| `tool/live_ops_staging.env` (had service_role) | **Moved offline** quarantine; stub left; prova `A1_3101_STAGING_ENV_QUARANTINE.json` |
| `loadLiveOpsStagingEnv` | Refuses under `FLEABER_FORCE_PROD=1`; refuses `fxdk` URL unless `FLEABER_ALLOW_STAGING_OPS=1` |
| `supabase/.temp/project-ref` | `fxdkn…` → **`bpmp…`** (`A1_3101_CLI_PROJECT_REF.json`) |
| CredMan `FleaberStripeSecretTest` / `WebhookTest` | **Present, kept** — Stripe TEST **inside PROD**; not rotated (would break PROD Stripe-TEST ops) |
| `set_livekit_supabase_secrets.ps1` default | TEST → **PROD** |

---

## 4. Webhooks / automations / suspend

| Item | Action |
|---|---|
| `stripe-webhook/README.md` | **Replaced** — PROD-only deploy; explicit “Stripe TEST ≠ Supabase TEST”; no `fxdk` recipes |
| `deploy_edge_functions_safe.ps1` | Empty/unknown ref refused; **TEST deploy requires** `-AllowDestructiveStaging` |
| Suspend TEST project | **Evaluated:** dump verified → **SAFE_TO_PAUSE_AFTER_OWNER_ACK**; **not paused** this pass; **no delete** |
| Prova | `A1_3101_SUSPEND_EVAL.json` |

---

## 5. Fail-closed code (mergeable branch)

| File | Change |
|---|---|
| `lib/backend/supabase/supabase.dart` | `fromEnvironment` + refuse empty prod URL + **refuse TEST URL in production** + **product/release** (`dart.vm.product`) refuses silent TEST |
| `test/fleaber_supabase_env_gate_test.dart` | Negatives 1–2 + product-build guards — **8 passed** |
| `fleaber_supabase_env.dart` | Document PROD-only alignment |
| `tool/live_ops_staging_client.dart` | Force-prod / allow-staging-ops gate |
| Continuity COMMANDER / ARCHITECTURE | **SUPABASE PROD ONLY** rules 13–16 + ADR row |

**A3:** rebase/merge this branch **before** final bake so source tip ≠ published trap closes (A4 NEG7).

---

## 6. Negative tests 1–7 (A4 list)

| # | Test | Result | Proof |
|---|---|---|---|
| 1 | `FLEABER_ENV=production` + empty URL → throws | **PASS** | `A1_3101_NEG_UNIT_GATE.log` (+8) |
| 2 | Production define with `fxdkn…` URL → throws | **PASS** | same |
| 3 | Delivered APK/Hub auth host = `bpmp…` | **HANDOFF A3** after bake from this tip | Gate script already in tree; prior 3100 was A3 branch |
| 4 | Scripts refuse `live_ops_staging.env` when `FLEABER_FORCE_PROD=1` | **PASS** | loader + `A1_3101_NEG4_FORCE_PROD.log` + quarantine |
| 5 | CLI linked ref ≠ TEST for delivery | **PASS** | `A1_3101_NEG5_CLI.log` / `CLI_PROJECT_REF.json` = `bpmp…` |
| 6 | Buyer+seller both 3100 | **HANDOFF A3** (buyer was 3001 per A4) | Devices not claimed by A1 |
| 7 | Rebuild from **merged** product tip still passes 1–3 | **READY** — this PR is the mergeable tip; C1 merge → A3 bake | `A1_3101_SOURCE_GATE_PROOF.json` |

Extra: deploy to TEST without flag → refused (`A1_3101_NEG_DEPLOY_TEST_REFUSED.log`).

---

## 7. PROD still works

| Probe | Result |
|---|---|
| `live_ops_production.env` URL | `https://bpmpkzwnrbmuqnhgdscf.supabase.co` |
| `GET /auth/v1/health` + anon | **200** GoTrue |
| REST root | 401 without table (expected) |
| Prova | `A1_3101_PROD_STILL_WORKS.json` |

No PROD schema writes this mission beyond continuity docs on disk. No Stripe LIVE money moves. No receipt confirm on `48fbe3f2`.

---

## 8. Open / handoff

| Item | Owner |
|---|---|
| Merge this branch into product tip before A3 final bake | C1 |
| NEG3/6/7 bake + dual-device 3100 | A3 |
| Pause TEST project after owner ack | Owner / A1 follow-up |
| Matrix / C3 PASS | **Not claimed** — NO-GO |

---

## Anti-regression

- BATATA: no live player / Arena / Mux / Create sheet edits  
- Financial holds / `48fbe3f2` untouched  
- Secrets not in ZIPs; quarantine offline only  
- Stripe TEST CredMan retained for PROD Stripe-TEST mode  
