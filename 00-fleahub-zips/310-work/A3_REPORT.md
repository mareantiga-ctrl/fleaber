# A3_REPORT — Mission 310 (Android / Hub / compile / publish / build gate)

**Agent:** A3 · `bc-669c11d8-0a77-56ef-9af3-0d3e6d842228`  
**Branch:** `cursor/a3-310-build-gate-2228` (product tip `87b3d43` + A1 `supabase.dart` gate from `c5e7f0d`)  
**When:** 2026-12-02 Europe/Lisbon  
**Authorized BD:** PRODUCTION `bpmpkzwnrbmuqnhgdscf` only (`tool/live_ops_production.env`)  
**Policy:** **NO-GO** · Stripe TEST · DPD OFF · ship_by OFF · no receipt confirm on `48fbe3f2` · no C3

Evidence: `00-fleahub-zips/310-work/A3/` (`a3-evidence/`, `provas/`)  
Peer: `A1_A3_DART_DEFINE_ANNOUNCE.md`, `A1_REPORT.md`

---

## Veredictos

| # | Tema | Veredicto |
|---|---|---|
| 0 | Prod URL confirm (`bpmp…`) | **PASS** |
| 1 | Divergence 3071→3081 who-built-what | **DOCUMENTED** |
| 2 | A1 dart-define gate integrated | **PASS** (unit 4/4) |
| 3 | Permanent delivery gate (URL+anon+SHA+negatives) | **PASS** |
| 4 | APK **3100** bake + artifact gate | **PASS** |
| 5 | Install seller TCL `JRK7AINR9DIJEQ8P` | **PASS** versionCode 3100 |
| 6 | Install buyer TCL `a698f0de` | **BLOCKED** offline at first install + retry ~18:42 Europe/Lisbon (adb kill-server + ~2 min poll) — only seller on bus |
| 7 | Hub **310-C1** bake + artifact gate + publish | **PASS** live stamp `3100-c1-20261202_183537` |
| 8 | Live Hub network → prod host | **PASS** (live `main.dart.js` prodAuthHost≥1) |
| 9 | Financial / receipt | **NOT TOUCHED** (A1 OPEN on `48fbe3f2`) |
| — | GO comercial | **NO-GO** |

---

## 1. Divergence evidence (3071 → 3080/3081)

ASCII host scan of retained APKs + C3 309 + A3 re-probe:

| Artifact | Builder | Prod `bpmp` | Staging `fxdk` | Notes |
|---|---|---:|---:|---|
| `fleaber-3071-release.apk` | A3 `bc-c7400b28` — `flutter build apk --release --build-number=3071` **without** dart-define | 0 | 27 | Report: `307.1-work/A3_REPORT.md` |
| `fleaber-3080-release.apk` | C1 Mission 308 product tip | 0 | 27 | `supabase.dart` hardcoded staging; Hub scripts’ dart-defines were **no-ops** |
| `fleaber-3081-release.apk` | C1 Mission 308.1 | 0 | 27 | Same; live Hub stamp `3081-c1-20261202_063809` also staging-only |
| Buyer device APK **3001** (pre-divergence) | earlier bake | prod host present | — | Still on `a698f0de` until 3100 install |
| Seller device APK **3081** | field install | staging-only | — | Replaced by **3100** |

Root cause after `7e34ae5` consolidate: `lib/backend/supabase/supabase.dart` dropped `String.fromEnvironment` and hard-assigned test URL/anon. Orphaned `fleaber_supabase_env.dart` remained unused. A1 Mission 310 restored compile-time defines + refuse silent test when `FLEABER_ENV=production`.

Prova: `A3/provas/DIVERGENCE_3071_3081_HOSTS.md`

---

## 2. Permanent delivery gate

Script: `tool/reports/mission-310/delivery_gate_prod.ps1`

Checks:

1. Explicit `live_ops_production.env` URL == `https://bpmpkzwnrbmuqnhgdscf.supabase.co` + anon present  
2. Source wiring: `fromEnvironment` for URL/anon/env + `fleaberResolveSupabaseUrl` + silent-fallback refusal  
3. Negative unit tests: `test/fleaber_supabase_env_gate_test.dart` (4 passed)  
4. Artifact SHA256 + **prod auth host** required; staging-**only** artifacts fail  
5. Negative control: APK **3081** → **GATE_FAIL** (prodHits=0)  
6. A1 residual JWT/dev-default literals allowed only when prod auth host is also baked

---

## 3. APK 3100

| Field | Value |
|---|---|
| Command | `flutter build apk --release --build-number=3100` + `--dart-define-from-file` (ENV=production, URL=bpmp, anon from env) |
| Path | `00-fleahub-zips/310-work/A3/provas/fleaber-3100-release.apk` |
| SHA256 | `1A80653217018626B73E6DDC72133A39D5EC3907F42F03DFA3914FF8C1FFB6FF` |
| Gate | prodAuthHost=3 · testAuthHost=0 · **PASS** |
| Seller install | `JRK7AINR9DIJEQ8P` · versionCode **3100** · lastUpdate **2026-12-02 18:35:48** Europe/Lisbon |
| Buyer install | `a698f0de` **still offline** (retry 18:42 Europe/Lisbon; prova `buyer_install_3100_retry_status.txt`) — needs USB |

Defines JSON with anon was **deleted** after bake (not left in evidence).

---

## 4. Hub 310-C1

| Field | Value |
|---|---|
| Stamp | `310-C1` |
| fleaber_build | `3100-c1-20261202_183537` |
| Live | `https://fleaber.pt/fleahub/version.json` → stamp 310-C1 / build 3100 |
| Built JS gate | prodAuthHost=3 · **PASS** |
| Live JS gate | same SHA · **PASS** |
| Apex | HTTP 200 |
| Backup | OVH `pre_272_20261202_183935` before cutover |

Note: first hub script run aborted on Flutter Wasm stderr under `$ErrorActionPreference=Stop`; web output was valid; publish resumed after artifact gate. Script patched to tolerate Flutter stderr warnings.

---

## 5. Devices / claim

Claim file: `00-fleahub-zips/310-work/DEVICE_CLAIM_A3.txt`

| Serial | Role | State |
|---|---|---|
| `JRK7AINR9DIJEQ8P` | Seller TCL | **3100** installed · force-stopped after probe |
| `a698f0de` | Buyer TCL | Still disconnected after retry — **pending 3100** until USB |

No lives opened. No receipt confirm. No Stripe LIVE / DPD commercial.

---

## 6. Anti-regression

- Took A1 `supabase.dart` + `fleaber_supabase_env_gate_test.dart` (no rewrite of A1 resolver)  
- Bootstrap error UI restored in `main.dart` (fail-closed white-screen guard)  
- BATATA: no live player / Arena / Mux / Create sheet / PrimaryButton changes  
- Financial holds / `48fbe3f2` untouched (A1 OPEN)

---

## 7. Open for peers / Master

| Item | Owner |
|---|---|
| Reinstall buyer TCL when `a698f0de` reconnects (USB) | A3 — waiting device; APK ready at `A3/provas/fleaber-3100-release.apk` |
| `48fbe3f2` reconciliation — **do not confirm receipt** | A1 / Master |
| GO | **NO-GO** until Master |

