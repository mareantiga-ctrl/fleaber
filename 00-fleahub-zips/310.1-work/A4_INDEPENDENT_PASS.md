# A4 — Independent pass 310.1 (Phase 1)

**Date:** 2026-12-02 Europe/Lisbon · **Role:** A4 crosscut (read-only)  
**Mission:** 310.1 — close 310 + definitive TEST DB block  
**Constraints:** PROD-only writes `bpmpkzwnrbmuqnhgdscf` · TEST `fxdknzrqjenzqcvnwqqq` forbidden for delivery · **NO-GO** · no C3 mobilize · **no #60** · matrix **927/814/51/45/16** unchanged · C1 ≠ C3 PASS  
**Phase 2:** deferred until formal A1–A3 `*_REPORT.md` land (fails table + FINAL zip + `HANDOFF_C3`)

Stripe TEST / DPD QA inside PROD Supabase ≠ Supabase TEST. Never confuse them.

---

## Verdict (Phase 1)

Mission **310** restored **seller APK 3100 + Hub 310-C1** to PROD auth host, but the **definitive TEST block is not closed**:

1. **Product/docs base tree still hardcodes TEST** in `lib/backend/supabase/supabase.dart` (no `fromEnvironment`). A1/A3 gate exists only on **unmerged** mission branches / baked artifacts.  
2. **Buyer `a698f0de` is ONLINE but still APK 3001** (not 3100) — dual-device coherence incomplete.  
3. **Active bypass surfaces remain:** staging service-role env file, CredMan Stripe TEST secrets, CLI `project-ref` → TEST, dozens of tool scripts, Edge README deploy examples, debug/default path that still dials TEST when `FLEABER_ENV≠production`.  
4. **source ≠ published:** live Hub/APK 3100 ≠ base-branch source; local Hub tree ≠ live Hub.

**NO-GO.** Matrix lines closed this phase: **0**. Do not mobilize C3. Do not run #60.

---

## 1. Live surfaces (A4 re-probe this pass)

| Surface | State | Proof |
|---|---|---|
| Hub live `fleaber.pt/fleahub/` | stamp **310-C1** · `fleaber_build=3100-c1-20261202_183537` · mission 310 | `version.json` 2026-12-02 Europe/Lisbon |
| Hub live `main.dart.js` | **7 539 825** B · ASCII **PROD=5** · **TEST=2** | Download + scan; residual TEST = gate/staging-ref checks (still dials PROD when `FLEABER_ENV=production`) |
| Hub local `deploy/fleaber_pt/fleahub/main.dart.js` | **7 678 303** B · **TEST=4** · **PROD=1** | **≠ live** — do not treat local as published |
| Seller TCL `JRK7AINR9DIJEQ8P` | `versionCode=3100` · lastUpdate `2026-12-02 18:35:48` Europe/Lisbon | `adb dumpsys` |
| Buyer TCL `a698f0de` | **ONLINE** · `versionCode=3001` · lastUpdate `2026-11-29 21:35:09` | USB present; **3100 install still pending** |
| Disk APK `build/.../app-release.apk` | SHA256 `1A806532…FFB6FF` · scan **TEST=3 PROD=6** | Matches Mission 310 A3 3100 artifact |
| Buyer installed APK | SHA256 `6A109D02…C982F` · scan **TEST=9 PROD=3** | Pulled from device; **not** 3100 |
| CredMan | `FleaberProdPostgres` present · `FleaberStripeSecretTest` **present** · `FleaberStripeWebhookTest` **present** · Live Stripe secrets present | `cmdkey /list` names only |
| Ops env | `tool/live_ops_production.env` → `bpmp…` · `tool/live_ops_staging.env` → `fxdkn…` **(+ service_role key on disk)** | Key names only; no secrets copied |
| Supabase CLI link | `supabase/.temp/project-ref` = **`fxdknzrqjenzqcvnwqqq`** | Stale TEST link on worker tree |
| MCP project list | Does **not** list PROD `bpmp…` nor Fleaber TEST `fxdkn…` | Incomplete vs CredMan |

### Devices — owner requirement gap

Owner requires latest build on **both** phones + Hub published.  
**Hub + seller:** 3100 / 310-C1. **Buyer:** still 3001 → **FAIL vs owner gate** until A3 installs 3100.

---

## 2. Bypass hunt (TEST still reachable)

| # | Bypass class | Finding | Severity | Owner |
|---|---|---|---|---|
| B1 | **Base source silent TEST** | On `cursor/a4-310-independent-pass-199a` / docs tip: `supabase.dart` assigns `_kSupabaseUrl` / anon to `fxdkn…` literals. `rg fromEnvironment\|FLEABER_SUPABASE lib` on that tip → no binding in the client entry. | **P0** | A1 (land gate into product tree) + A3 (rebuild after merge) |
| B2 | **Unmerged gate / rebuild trap** | A1/A3 branches restore `String.fromEnvironment` + refuse silent TEST when `FLEABER_ENV=production`, but **`_devDefaultUrl` still = TEST**. Any `flutter run` / release without defines → TEST. Product tip without merge → B1. | **P0** | A1 harden + C1 merge plan |
| B3 | **Orphan resolver** | `fleaber_supabase_env.dart` still documents `FLEABER_ALLOW_STAGING_RELEASE`; **not** wired from current `supabase.dart` on A1 tree (inline resolver instead). Two policies = drift risk. | **P1** | A1 |
| B4 | **Staging ops file** | `tool/live_ops_staging.env` present with URL `fxdkn…` + `SUPABASE_SERVICE_ROLE_KEY` + QA passwords. Any script importing `live_ops_staging_client` hits TEST. | **P0** (credential/cache) | A1 revoke/quarantine |
| B5 | **CredMan Stripe TEST** | `FleaberStripeSecretTest` + `FleaberStripeWebhookTest` still listed. (Stripe TEST **inside PROD** is allowed by mission — but secrets usable against wrong project if mis-aimed.) | **P1** watch | A1/A2 clarify aim; do not delete LIVE |
| B6 | **CLI project-ref** | `supabase/.temp/project-ref` → TEST. Accidental `supabase functions deploy` / db push without `-ProjectRef` risk. | **P0** | A1 / ops |
| B7 | **Tooling corpus** | ≥25 `tool/*` scripts hardcode or **require** `fxdkn…` / `live_ops_staging.env` (auth dumps, RLS probes, maestro prepare, bot_sim, hub_seo_staging_check, deploy examples). | **P1** | A1 inventory → fail-closed wrappers |
| B8 | **Edge docs** | `supabase/functions/stripe-webhook/README.md` still shows deploy `--project-ref fxdkn…`. Conflicts with mission-integrity “never publish webhook from stub / wrong ref”. | **P1** | A1 |
| B9 | **Deploy script staging lane** | `deploy_edge_functions_safe.ps1` still allows staging with `-AllowDestructiveStaging` (intentional for `delete-test-account`) — OK if gated; still a human bypass. | **P2** | A1 keep fail-closed |
| B10 | **Local Hub cache** | Local `deploy/fleaber_pt` TEST-dominant ≠ live PROD Hub. Agents/humans opening local folder think they validated production. | **P1** | A3 refresh or quarantine |
| B11 | **Buyer binary / session cache** | Buyer 3001 binary string-profile ≠ seller 3100; auth/session SharedPreferences may keep stale project JWT until clear/reinstall. | **P0** (devices) | A3 install 3100 + clear app data if host flips |
| B12 | **A1 CRITICAL CSV noise** | `A1_3101_TEST_REF_CRITICAL.csv` lists `supabase.dart` under **both** PROD and TEST because the file mentions both refs. Inventory ≠ “PROD still dials TEST”. A4 treats string inventory as **input**, not as runtime truth. | note | A4 Phase 2 review |

### Negative tests A4 expects from A1 (not executed as PASS here)

1. Release with `FLEABER_ENV=production` and **empty** URL → **throws** (no TEST dial).  
2. Production define with URL containing `fxdkn…` → **throws**.  
3. Delivered APK/Hub ASCII: auth host = `bpmp…`; runtime network = PROD only.  
4. Scripts refusing `live_ops_staging.env` when `FLEABER_FORCE_PROD=1` / mission gate.  
5. CLI linked ref ≠ TEST for delivery commands.  
6. Buyer+seller both 3100 after A3.  
7. Rebuild from **merged** product tip (not only worktree) still passes 1–3.

---

## 3. source ≠ published map

| Artifact | Host profile | Same as base `supabase.dart` (hardcoded TEST)? |
|---|---|---|
| Base/docs tip source | TEST hardcoded | **YES — is the bug** |
| A1/A3 branch source | Gate + TEST as debug default | Partially fixed; not product tip |
| Live Hub 310-C1 | PROD dial (residual TEST strings) | **NO** (baked from A3 branch) |
| Seller APK 3100 | PROD dial (residual TEST strings) | **NO** |
| Buyer APK 3001 | Distinct older bake (TEST string hits dominate scan) | **NO** (and not 3100) |
| Local Hub tree | TEST-dominant | **NO** vs live; **YES-ish** vs old TEST era |

**Rule for 310.1:** permanent block fails until **merged source + both devices + Hub + tooling** cannot silently return to TEST.

---

## 4. Matrix baseline (disk — not reset)

Source: `docs/cobertura-fleaber/data/MATRIZ_MESTRA_FLEABER.csv` (Import-Csv this pass).

| Metric | Count |
|---|---:|
| Total | **927** |
| PASS_ATUAL | 570 |
| PASS_VALIDO | 240 |
| PASS_PROVISORIO | 4 |
| **Approved sum** | **814** |
| FAIL_ATUAL | **51** |
| PARTIAL | **45** |
| BLOCKED | **16** |
| ADIADO_POR_DECISÃO_DO_PROPRIETÁRIO | **1** |
| Lines closed this mission (Phase 1) | **0** |

Matches Mission 310 placar. **C1 ≠ C3 PASS.** A4 does not alter C3 official states.

### #60

**Do not request / do not run** tips+raffle human pedido `#60` (`TIPS-RIFA-E2E`). Carry hold into Phase 2 `HANDOFF_C3` without scheduling.

---

## 5. Carry from Mission 310 (not re-accepted)

| Item | Status entering 310.1 |
|---|---|
| Seller 3100 + Hub 310-C1 on PROD | Reconfirmed live |
| Buyer 3100 | **Still missing** (device now USB-online — A3 unblock) |
| Order `48fbe3f2` financial OPEN | Still OPEN — no receipt confirm |
| QA wallets `under_review` 128.45 / 14.15 | Hold until Master decision |
| 20 suspended screen retests | Eligible to *schedule* only after buyer 3100 + TEST block; **not** auto-PASS |
| FINAL 310 zip | Exists; 310.1 needs new FINAL `310.1-C1-ENCERRAMENTO-BLOQUEIO-TEST-FLEABER.zip` |

---

## 6. Fails to send back (preview — Phase 2 formalizes)

| To | Fail / gap | Why |
|---|---|---|
| **A1** | Permanent TEST block incomplete | Base source hardcoded; staging.env+service_role; CLI ref TEST; Stripe TEST CredMan still present; orphan env policy; scripts/README bypasses |
| **A3** | Buyer not on 3100; local Hub stale | Owner “both phones + Hub” unmet; session/cache risk |
| **A2** | (watch) finance OPEN + cron orphans | Do not fake money; keep 128.45/14.15 holds; no receipt on `48fbe3f2` |
| **C1** | Do not claim C3 PASS / GO | Matrix untouched; independent retests not run |

Formal A1–A3 `*_REPORT.md` for 310.1 **not** present at Phase 1 close (A1 has inventory CSVs only). Phase 2 starts when those reports exist.

---

## 7. What Phase 1 does *not* do

- No product code edit, rebuild, Hub publish, migration, Edge deploy, CredMan delete, matrix write.  
- No FINAL zip yet.  
- No acceptance of A1 inventory as completed isolation.  
- No #60, no C3 mobilize.

---

## Evidence index

- `_a4_scratch/A4_3101_PHASE1_FACTS.txt`  
- `_a4_scratch/hub_version.json` + `hub_main.dart.js`  
- Buyer APK pull SHA `6A109D02…`  
- Seller disk APK SHA `1A806532…`  
- Prior Mission 310: `00-fleahub-zips/310-work/A4_*` + `HANDOFF_C3.md`  
- A1 early inventory (not accepted): `fleaber-a1-3101/00-fleahub-zips/310.1-work/provas/A1_3101_TEST_REF_*.csv`  
- Matrix CSV counts above  

**Status:** Phase 1 **COMPLETE** · waiting A1–A3 formal reports for Phase 2.
