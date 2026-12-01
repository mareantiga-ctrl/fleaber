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
| FB «Ver reservas» → `facebook_manual` only | **Restored** | Master OK — Abrir saco stays omnichannel |
| Saco dual-count `N neste live · M no saco` | **Restored** | Player Hub bag panel |
| Cycle CTAs `_constrainCycleCta` | **Preserved** | Already on A2 tip chat |
| Artigos gravados | **Live Hub** | Patched into published JS |
| CP autofill Definições (+ dados profissionais) | **Restored** | Load-time autofill kept on embedded Conta |
| Perfil ⋮ Denunciar Builder | **Restored** | Position fix |
| Apex `index.html` + Caddy OM-APEX-ROOT | **Live** | apex HTTP 200 |

Markers: `C1-307.1 / F-A3-303-*` / Master FB note in player.

---

## 2. Stripe return (F-A3-303-STRIPE-RETURN-HOME) — coordination

| Surface | State |
|---------|--------|
| `lib/flutter_flow/nav/nav.dart` stripe-success | Already lands **Mensagens** / H10 chat (`openMensagens` / `openH10Conversation`) — **not rewritten by A3** (A1 owns guest return) |
| Hub published JS (this turn) | **Stage-from-304** — does **not** include dirty nav Mensagens fix |
| CPI `success_url` | Edge settle → `/fleahub/#/stripe-success?...` then SPA nav |
| Android Intent fallback | Still `https://fleaber.pt/fleahub/` (A1) |

Peer note: `00-fleahub-zips/307.1-work/A3_TO_A1_STRIPE_RETURN.txt`  
A3 did **not** block Hub publish waiting on A1.

---

## 3. Hub publish + apex

| Check | Result |
|-------|--------|
| Live `version.json` | **mission 307.1 / build 3071** · stamp `307.1-C1` · `3071-c1-stage304-20261201_193731` |
| Apex `https://fleaber.pt/` | **200** + bridge to `/fleahub/` |
| Search copy | **Artigos gravados** present; old string absent |
| Caddy | Validated + reloaded |
| assetlinks | 200 (unchanged) |
| Method | Stage republish from mission-304 web + JS copy patch + apex (full `flutter build web` blocked — see §5) |

Evidence: `a3-evidence/publish_3071_stage.log`

Scripts:
- `tool/reports/mission-3071/build_publish_hub_3071.ps1` (full rebuild — blocked)
- `tool/reports/mission-3071/publish_hub_3071_from_304_stage.ps1` (**used**)

---

## 4. APK 307.1 + TCL

| Check | Result |
|-------|--------|
| `pubspec` / target | `1.0.0+3071` |
| `flutter build apk --release --build-number=3071` | **FAIL** — same product-tree compile gaps as web |
| TCL `JRK7AINR9DIJEQ8P` | Claimed by A3; **no new APK install** this turn |
| Prior APK on device | Still **3040** (from mission 307/304) |

Evidence: `a3-evidence/apk_build_3071.log`  
Device claim: `DEVICE_CLAIM_A3.txt` (release after next successful APK install)

---

## 5. Product-tree compile blocker (inherited)

Full `flutter build web/apk` fails: thinned git/product checkout missing or mismatched fuller Hub-era APIs (ProfilesDirectoryTable, raffle helpers, embedded shell widgets, legal_texts, staff/wallet surfaces, …).

A3 restored many support files from `fleaber-hub-e69` / `fleaber-c3-full-snap` / `fleaber-c5-web` into the WT to close gaps; residual errors remain (staff sessions, wallet service, refund typing, …). **Not** a destructive reset — additive recovery only.

**Next for C1 / integrated tree:** finish coherent restore until `flutter build web` + `apk` green, then republish Hub from source (picks up nav Mensagens) and install APK 3071 on TCL.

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
- A1 nav/CPI not overwritten by A3

---

## 8. Classification (A3 scope)

| Item | Classification |
|------|----------------|
| FB Ver reservas / Abrir saco | **Corrigido aguarda reteste C3** (code) · Hub stage may lag player APK |
| Saco dual-count | **Corrigido aguarda reteste C3** |
| Artigos gravados | **Verificação técnica C1** PASS live Hub |
| Apex 404 | **Corrigido** live 200 |
| CP autofill / perfil ⋮ | **Corrigido aguarda reteste C3** (code; needs APK) |
| APK 3071 + TCL | **Bloqueado** product-tree compile |
| Full Hub rebuild from source | **Bloqueado** same |
| Stripe return Mensagens | **A1** · nav WT OK · Hub stage-304 may still show old return until source rebuild |

---

## 9. Evidence index

| Path | Content |
|------|---------|
| `00-fleahub-zips/307.1-work/A3_REPORT.md` | This report |
| `00-fleahub-zips/307.1-work/A3_TO_A2_PEER_NOTE.txt` | Device / file ownership |
| `00-fleahub-zips/307.1-work/A3_TO_A1_STRIPE_RETURN.txt` | Stripe return coordination |
| `00-fleahub-zips/307.1-work/a3-evidence/publish_3071_stage.log` | OVH publish |
| `00-fleahub-zips/307.1-work/a3-evidence/apk_build_3071.log` | APK fail |
| `00-fleahub-zips/307.1-work/a3-evidence/flutter_web_compile_3071*.log` | Compile residuals |
| `00-fleahub-zips/307-work/A3_REPORT.md` | Prior mission 307 A3 |
