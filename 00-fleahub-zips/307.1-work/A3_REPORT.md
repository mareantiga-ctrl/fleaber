# Mission 307.1 — A3 Report (Hub / APK / Facebook UX)

**Agent:** A3 replacement · `bc-c7400b28-9a37-556d-af17-7d51890c1046` · FSA-10  
**Prior A3:** `bc-2bbff473` (worker lost) — resumed from WT hunks + `307-work/A3_REPORT.md`  
**Machine:** Windows DESKTOP-7V43EAE · Repo `C:\Users\Casa\Desktop\Fleaber\fleaber`  
**Branch:** `cursor/a3-hub-apk-3071-1046`  
**Base:** `cursor/a2-3071-logistics-close-ec44`  
**Policy:** NO-GO · Stripe TEST · DPD comercial OFF · ship_by OFF · domain **.pt**

---

## 1. Restored A3 hunks (A2 tip wipe)

| Hunk | Status in product tree | Notes |
|------|------------------------|-------|
| FB «Ver reservas» → `facebook_manual` only | **Restored** + in APK 3071 | Master OK — Abrir saco stays omnichannel |
| Saco dual-count `N neste live · M no saco` | **Restored** + in APK 3071 | Player Hub bag panel |
| Cycle CTAs `_constrainCycleCta` | **Preserved** | Already on A2 tip chat |
| Artigos gravados | **Live Hub** | In source web build + gate |
| CP autofill Definições (+ dados profissionais) | **Restored** + in APK 3071 | Load-time autofill kept on embedded Conta |
| Perfil ⋮ Denunciar Builder | **Restored** + in APK 3071 | Position fix |
| Apex `index.html` + Caddy OM-APEX-ROOT | **Live** | apex HTTP 200 |

Markers: `C1-307.1 / F-A3-303-*` / Master FB note in player.

---

## 2. Stripe return (F-A3-303-STRIPE-RETURN-HOME) — A1 PR #7 included

| Surface | State |
|---------|--------|
| `lib/flutter_flow/nav/nav.dart` | **Merged** from A1 PR #7: `requireAuth: false`; guest/auth → `ListaConversas` + `orderId` / snackbar; **no Home fallback** |
| CPI `returnOptions.sellerId` | `liveSellerId \|\| metaSellerId` in product tree |
| Hub published JS | Source rebuild includes `stripe_return_guest` + `listaConversas` (see §3 stamp) |
| Android Intent fallback | Still `https://fleaber.pt/fleahub/` (A1) |

Peer: A1 branch `cursor/a1-guest-stripe-return-mensagens-d399` (PR #7).  
Classification: **Corrigido aguarda reteste C3** (fresh guest Hosted Pay).

---

## 3. Hub publish + apex

| Check | Result |
|-------|--------|
| Live Hub method | **Source `flutter build web`** (compile unblocked) → `publish_hub_3071_from_source_build.ps1` |
| Prior interim | Stage-from-304 `3071-c1-stage304-20261201_193731` (superseded by source+A1) |
| Live stamp | `307.1-C1` · build **3071** · **`3071-c1-src-a1return-20261201_200445`** |
| Apex `https://fleaber.pt/` | **200** + bridge to `/fleahub/` |
| Search copy | **Artigos gravados** present; old string absent |
| A1 gates | `stripe_return_guest` + `listaConversas` in `main.dart.js` |
| Caddy / assetlinks | Validated / 200 |

Evidence: `a3-evidence/publish_3071_source_a1return.log` (+ earlier `publish_3071_stage.log`)

Scripts:
- `tool/reports/mission-3071/publish_hub_3071_from_source_build.ps1` (**current**)
- `tool/reports/mission-3071/publish_hub_3071_from_304_stage.ps1` (interim)
- `tool/reports/mission-3071/build_publish_hub_3071.ps1` (full rebuild+publish)

---

## 4. APK 307.1 + TCL (owner ask)

| Check | Result |
|-------|--------|
| Device serial | **`JRK7AINR9DIJEQ8P`** confirmed (model 6102D / Cruze_Lite — large TCL seller) |
| Claim | `00-fleahub-zips/307.1-work/DEVICE_CLAIM_A3.txt` |
| Package | `pt.fleaber.app` |
| `flutter build apk --release --build-number=3071` | **PASS** |
| Install | `adb -s JRK7AINR9DIJEQ8P install -r` → **Success** |
| On-device stamp | **versionCode=3071** · versionName=1.0.0 · lastUpdateTime **2026-12-01 20:01:08** (Europe/Lisbon) |
| APK path | `00-fleahub-zips/307.1-work/a3-evidence/fleaber-3071-release.apk` |
| Also | `build/app/outputs/flutter-apk/app-release.apk` (same build) |

Evidence: `a3-evidence/APK_3071_TCL_INSTALL.txt`, `apk_build_3071_r5.log`

### Redmi (buyer) — owner ask

| Check | Result |
|-------|--------|
| Serial | **`d6pnqgz5jvnnbm9x`** (Redmi Note 8 Pro / begonia) |
| Claim | `DEVICE_CLAIM_A3_REDMI.txt` (TCL claim **released**) |
| Install | same APK as TCL · `adb install -r` Success |
| On-device | **versionCode=3071** · lastUpdate **2026-12-01 20:21:05** Europe/Lisbon |
| Evidence | `a3-evidence/APK_3071_REDMI_INSTALL.txt` |


Compile recovery: restored thin APIs from fuller trees (`fleaber-c5-web` / `fleaber-hub-e69` / `fleaber-c1-auth-recovery` / `fleaber-a1-return`) + `HomeMuxLiveCard.ratingLabel` nullable + android `applicationId`/`namespace` **`pt.fleaber.app`** (was wrongly `com.mycompany.fleaber`).

---

## 5. Product-tree compile (updated)

| Surface | Status |
|---------|--------|
| `flutter build apk --release +3071` | **PASS** |
| `flutter build web --release --base-href /fleahub/` | **PASS** |
| Residual | Additive restores only — do not wipe A1 nav / A3 player hunks |

---

## 6. FB architecture (Master)

- **Ver reservas** = Facebook-specific (`facebook_manual` filter) — **Master OK**
- **Abrir saco** = omnichannel — unchanged

---

## 7. Anti-regressions

- No Marketplace↔Diretos redesign
- No soft-hold / money / RLS weakening
- FleaberPrimaryButton reused on bag CTAs
- Cycle CTAs width constraint preserved
- A2 logistics tip / hand pago not reverted
- A1 nav/CPI surgically merged (not wholesale tip overwrite)

---

## 8. Classification (A3 scope)

| Item | Classification |
|------|----------------|
| FB Ver reservas / Abrir saco | **Corrigido aguarda reteste C3** (in APK 3071) |
| Saco dual-count | **Corrigido aguarda reteste C3** |
| Artigos gravados | **Verificação técnica C1** PASS live Hub |
| Apex 404 | **Corrigido** live 200 |
| CP autofill / perfil ⋮ | **Corrigido aguarda reteste C3** (APK 3071 installed) |
| APK 3071 + TCL | **PASS** install verified |
| Full Hub rebuild from source | **PASS** (web) · republish with A1 return |
| Stripe return Mensagens | **Corrigido aguarda reteste C3** (code + Hub source stamp) |

---

## 9. Evidence index

| Path | Content |
|------|---------|
| `00-fleahub-zips/307.1-work/A3_REPORT.md` | This report |
| `00-fleahub-zips/307.1-work/DEVICE_CLAIM_A3.txt` | TCL claim |
| `00-fleahub-zips/307.1-work/a3-evidence/APK_3071_TCL_INSTALL.txt` | Serial + version + path |
| `00-fleahub-zips/307.1-work/a3-evidence/fleaber-3071-release.apk` | APK artifact (~143–150 MB) |
| `00-fleahub-zips/307.1-work/a3-evidence/apk_build_3071_r5.log` | APK build PASS |
| `00-fleahub-zips/307.1-work/a3-evidence/hub_web_build_3071_r1.log` | Web build PASS |
| `00-fleahub-zips/307.1-work/a3-evidence/publish_3071_source_a1return.log` | OVH source publish |
| `00-fleahub-zips/307.1-work/A3_TO_A1_STRIPE_RETURN.txt` | Stripe return coordination |
| `00-fleahub-zips/307-work/A3_REPORT.md` | Prior mission 307 A3 |

---

## 10. ZIP refresh request

**Ready for ZIP refresh** — APK 3071 on TCL + A3_REPORT stamps + Hub source/A1-return publish evidence. Coordinator / packer: refresh `00-fleahub-zips` delivery ZIP from `307.1-work/` (+ evidence; APK optional/large).

