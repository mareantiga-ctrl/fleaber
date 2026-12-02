# A4 — Independent pass 310 (Phase 1)

**Date:** 2026-12-02 Europe/Lisbon · **Role:** A4 crosscut (read-only)  
**Scope:** envs 309 + device/Hub artifacts · matrix baseline · repo deltas 3071→3081 · risks  
**Constraints:** production-only Supabase authorized · **NO-GO** · no C3 mobilize · no human #60 · matrix no reset · C1 ≠ C3 PASS  
**Phase 2:** deferred until A1–A3 correction reports land (FINAL zip + `HANDOFF_C3.md` later)

---

## Verdict (Phase 1)

The live App **3081** and published Hub **3081** execute the **test** Supabase project `fxdknzrqjenzqcvnwqqq`.  
Ops / CredMan / C1 server corrections / 309 auditor SQL target **production** `bpmpkzwnrbmuqnhgdscf`.  
Root cause of “dart-define didn’t save us”: `lib/backend/supabase/supabase.dart` **hardcodes** the test URL/anon key and has **zero** `String.fromEnvironment` / `FLEABER_SUPABASE_*` reads — build flags do not bind.  
**NO-GO.** No matrix line closed. C1 work is not C3 PASS.

---

## 1. Environment map (authoritative for 310)

| Surface | Project ref | How proven this pass | Notes |
|---|---|---|---|
| **Source default** `lib/backend/supabase/supabase.dart` | `fxdknzrqjenzqcvnwqqq` (TEST) | File on disk + same at `87b3d43` and tip of `cursor/a3-hub-apk-3071-1046` | `_kSupabaseUrl` / `_kSupabaseAnonKey` literals. **No** `fromEnvironment`. `rg fromEnvironment\|FLEABER_SUPABASE lib` → **0 hits**. |
| **Dart-defines** `-DFLEABER_SUPABASE_URL=…` / `ANON_KEY` | **Do not bind** | A1 finding (folded here) + source inspection | 307.1 Hub compile logs *passed* `-DFLEABER_SUPABASE_URL=https://bpmpkzwnrbmuqnhgdscf.supabase.co` (`00-fleahub-zips/307.1-work/a3-evidence/flutter_web_compile_3071*.log`, `hub_publish_run_clean.txt`). Because the client never reads those defines, the bake still embeds TEST. Pre-310 hypothesis “Hub got prod via dart-define” is **false as a binding mechanism**. |
| **Hub live** `https://fleaber.pt/fleahub/` | TEST `fxdkn…` | A4 download 2026-12-02: `version.json` stamp `3081-c1-20261202_063809` / mission `308.1`; `main.dart.js` **7 537 011** bytes; ASCII hits **TEST=6 PROD=0** | Matches C3 309. |
| **Hub local tree** `deploy/fleaber_pt/fleahub/main.dart.js` | Mixed / not live | Local file **7 678 303** bytes; hits **TEST=4 PROD=1** | Same divergence C3 reported: local ≠ published. Do not treat local as public Hub. |
| **APK artifact** `build/app/outputs/flutter-apk/app-release.apk` (mtime 2026-12-02 06:37 Europe/Lisbon) | TEST | Zip extract scan: **TEST files ≥1 (3 hits), PROD=0**; SHA256 `BADC5274…494B8F` | Aligns with seller device 3081. |
| **APK artifact** `00-fleahub-zips/307.1-work/a3-evidence/fleaber-3071-release.apk` | TEST | Same scan pattern **TEST hits, PROD=0**; SHA256 `C3C3D7F1…73F8A1` | Asymmetric “prod define on Hub only” never reached the APK either; APK was always source-default TEST. |
| **TCL seller** `JRK7AINR9DIJEQ8P` | TEST (via APK 3081) | `adb` dumpsys: `versionCode=3081` · `versionName=1.0.0` · `lastUpdateTime=2026-12-02 06:38:22` | 309: empty `teste@teste.pt` on TEST base. |
| **TCL buyer** `a698f0de` | PROD (via APK **3001**) | `adb` dumpsys: `versionCode=3001` · `lastUpdateTime=2026-11-29 21:35:09` | Older bake that still embeds PROD host (C3 309). **Not** a substitute for fixing 3081. |
| **CredMan / ops PROD** | `bpmpkzwnrbmuqnhgdscf` | CredMan target `FleaberProdPostgres` **present** (user `postgres`, secret blob present — value not copied). `tool/live_ops_production.env`: `FLEABER_PROD_PROJECT_REF=bpmpkzwnrbmuqnhgdscf`, `SUPABASE_URL=https://bpmpkzwnrbmuqnhgdscf.supabase.co`. A1: CredMan prod = `bpmpkzwnrbmuqnhgdscf`. | **Authorized single Supabase for 310 writes** = this ref only. MCP project list ≠ CredMan inventory (MCP may omit prod). |
| **C1 server fixes (stock `v_own_hold`, raffle handle, Edge sync 308.2)** | PROD | 309 INTEGRITY_MANIFEST + A1/A2/A4 309 adendas (not re-executed here) | Invisible to App 3081 / Hub live until clients point at PROD. |
| **Staging / test project** | `fxdknzrqjenzqcvnwqqq` | Source default + live Hub + 3081 APK | Must be isolated/blocked after backup per permanent gate — **not** deleted without owner. |

### Env map — one-line rule for rebuilds

Until `supabase.dart` reads `String.fromEnvironment('FLEABER_SUPABASE_URL')` (and anon) with a **fail-closed** default (or the literals are changed to PROD under explicit owner gate), **any** Hub/APK “production” dart-define is **cosmetic**. Negative test required: binary must contain `bpmpkz…` and must **not** contain `fxdkn…` (or document intentional dual-host strings).

---

## 2. Matrix baseline (disk — not reset)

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
| ADIADO_POR_DECISÃO_DO_PROPRIETÁRIO | **1** (`RT-A4-2954-001-FLEABER-COM-SSL`) |
| NOT_TESTED | 0 |
| % | **87.8%** (814/927) |
| Lines closed this mission (Phase 1) | **0** |

Matches 309 C3 placar / A4 adenda. Painel `PAINEL_COBERTURA.md` still shows mission-299 “810” wording — **file CSV 814 wins**. Proposal 957 is **not** in the matrix.  
**C1 ≠ C3 PASS.** Independent PASS count for commercial GO remains **0**.

### Suspended screen retests (carry to Phase 2 `HANDOFF_C3.md`)

From 309 A4 addenda — **20** controls: “reteste adiado até a base coincidir”. States unchanged; **0** historical PASS withdrawn; **0** new FAIL marked; matrix “adiado” stays **1**.

| Bucket | IDs (abbrev) |
|---|---|
| Ficha/login (4) | `F-A3-303-HUB-PRODUCT-NOT-FOUND-ANON` · `RT-D01-0201-HAP-0009` · `RT-D14-0402-HAP-0454` · `RT-D14-0403-HAP-0456` |
| Rifa/handle (4) | `TIPS-RIFA-E2E` (**#60** — do not run) · `GAP-A4-2972-RAFFLE-01` · `RT-A3-299-TIPS-RAFFLE` · `RT-A3-2972-GAP-PUSH-TIPS-RAFFLE` |
| Stock titular (3) | `F-A4-301-003` · `F-A4-301-004` · `RT-F-A4-297-001` |
| Edge/pagamento/carteira (9) | `STRIPE-RETURN-AUTH-CHAT` · `RT-A2-297-002-STRIPE-SUCCESS-404` · `RT-SUCCESS-URL` · `RT-C3-297-002-CHECKOUT-RETURN-CT` · `F-A4-301-009` · `IBAN-CONNECT-TEST` · `RT-A2-2973-CONNECT-SYNC-AFTER-ONBOARD` · `RT-A3-2972-GAP-WALLET-WITHDRAW` · `RT-A2-2973-TIP-STRIPE-PAY` |

13 already in the 927; 7 worklist-only. **#60** stays suspended until App+Hub+PROD coincide.

---

## 3. Repo deltas — 3071 git → 3081 / 308.2

| Ref | Commit | Role |
|---|---|---|
| 3071 APK/Hub worker branch tip | `4d0d938` (`cursor/a3-hub-apk-3071-1046`) | Build evidence path for 3071 |
| 308.2 integrity commit (309 gate) | `87b3d43` `chore(308.2): sync Edge stubs to PROD; fix guaranteed-holder stock; raffle handle` | Declared product baseline in 309 |
| Commits between | **3** | `7e34ae5` chore(308.1) consolidate · `61a50eb` fix(308.1) RPC/wallet/stock · `87b3d43` 308.2 |

**Unchanged across that range (critical):** `supabase.dart` still hardcodes `fxdkn…` at both ends — environment coherence was **never** fixed in 308/308.1/308.2 git.

**Stamp drift (309, still true as product fact):** Hub live stamp **3081**; git history for deploy stamps was already divergent in 309 (HEAD stamps vs published). This worker’s shared tree currently has untracked `deploy/fleaber_pt/**` (local Hub copy ≠ live size). A4 did **not** commit/publish stamps.

**This agent workspace note:** concurrent A1/A2/A3 branches share this machine. During probes A3 had **local WIP** toward `String.fromEnvironment` / fail-closed prod in `supabase.dart` — **not** live Hub/APK; **not** accepted here. Phase 2 reviews that correction against this map. A4 made **no** product code edit.

---

## 4. Risks (independent)

1. **Binding illusion (P0):** dart-defines for Supabase are non-functional → rebuilds can claim PROD while shipping TEST. Gate must hash-scan binaries, not trust CLI argv.  
2. **Split-brain UX:** seller 3081 + Hub on TEST (empty/new accounts); buyer 3001 on PROD; auditors/CredMan on PROD → false “login proves seller”, false guest-product causality (309).  
3. **Server fixes invisible:** `v_own_hold`, raffle handle, Edge hashes on PROD do not execute for 3081/Hub live.  
4. **Finance open on PROD only:** order `48fbe3f2`, wallet **128,45** (A1 309) remain facts of PROD — not what 3081 runs; still **NO-GO** / no LIVE Stripe / no commercial DPD. Connect/withdraw ambiguity on TEST empty account (14,15) stays unendorsed.  
5. **Hand-delivery cron / logistics** (A4 309 blind): broken on PROD read — separate from base mismatch; A2 310 may touch PROD under production-only rule — A4 will review in Phase 2, not rubber-stamp.  
6. **Local deploy ≠ live Hub:** using `deploy/fleaber_pt` as “what users see” fails (7678303 vs 7537011).  
7. **Matrix politics:** do not reset; do not promote C1 checks to C3 PASS; do not run #60 until coherence.  
8. **Credential simplification:** short password / `teste@teste.pt` path is TEST-empty account risk; keep QA-only; no password material in ZIPs.

---

## 5. What Phase 1 does *not* do

- No rebuild, no Hub publish, no migration, no Edge deploy, no matrix write, no #60, no C3 call.  
- No FINAL `310-C1-RESTABELECIMENTO-INTEGRAL-AMBIENTES-FLEABER.zip` yet.  
- No claim that A2 PROD patches (if any under `310-work/A2/`) are accepted — Phase 2 review.

---

## 6. Phase 2 preview (blocked on A1–A3 reports)

1. Review A1/A2/A3 corrections against this env map (PROD-only, negative binary tests, no silent TEST fallback).  
2. Assemble FINAL zip under `00-fleahub-zips/` + SHA256.  
3. Write `HANDOFF_C3.md`: 20 suspended retests + #60 hold + matrix 927/814/51/45/16 + NO-GO + “C1≠C3 PASS”.

---

## Evidence index (this pass)

- ZIP: `00-fleahub-zips/309-C3-DIVERGENCIA-BASES-APP-HUB.zip` (extracted under `310-work/_a4_scratch/309/`)  
- Pre-310: Project `docs/c1-pre-310-conclusoes.md` + brief `internal/mission-310-brief.md`  
- Live Hub: `version.json` + `main.dart.js` scratch copy  
- Devices: `JRK7AINR9DIJEQ8P`@3081 · `a698f0de`@3001  
- A1 fold-in: hardcoded `supabase.dart` / non-binding dart-defines / CredMan prod `bpmpkzwnrbmuqnhgdscf`  
- Matrix CSV counts as above  

**Status:** Phase 1 **COMPLETE** · waiting A1–A3 for Phase 2.
