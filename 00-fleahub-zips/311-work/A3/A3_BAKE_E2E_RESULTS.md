---
cursor:
  subagentId: "bc-4bb9c46c-5c55-586b-8280-bc3cdb8b36d9"
---

# A3 — Mission 311 bake + E2E results

**When:** 2026-12-04 Europe/Lisbon  
**NO-GO comercial** · Stripe TEST only · DPD comercial OFF · no QA wipe  
**Master tip:** `dd3823b79730501beb75b332a9e8c308685a12a4`

## Runtime versions (confirmed)

| Surface | Value |
|---|---|
| APK both phones | versionCode **3110** · versionName `1.0.0` |
| APK SHA-256 | `E2DFED1C0FC0974D8476F8DF8511F433EA1399944D0912482EA4C88A26AA913D` |
| APK git | `dd3823b` |
| Hub | https://fleaber.pt/fleahub/ · stamp **311-C1** · `3110-c1-20261204_073538` · git_sha `dd3823b…` |
| Devices | V seller **Redmi** `JRK7AINR9DIJEQ8P` = QA276 Vendedor 2 · B buyer **TCL** `a698f0de` = QA276 Comprador 2 |

Evidence: `00-fleahub-zips/311-work/a3-evidence/` · notes `a3-311-bake-e2e-apk.md` · `a3-311-bake-e2e-hub.md`  
Probe JSON: `A3_311_CATALOG_GUEST_PROBE.json` · `A3_311_GUEST_API_PARITY.json`

## E2E matrix

| ID | Result | Evidence / notes |
|---|---|---|
| Bake/install/Hub | **PASS** | APK both · Hub version.json live |
| F-309-002 buyer live-end | **PASS** | Buyer AO VIVO → **GRAVADO** after seller exit |
| F-309-003 seller live-end | **PASS** | Seller X → **Home Diretos**; BD `is_active=0` (both lives this window) |
| AD-311-04 raffle create UI | **PASS** | Live seller studio: no «Nova Rifa»; `liveRaffleCreateAllowed=false` |
| REG reserva toast | **PASS COM AVISO** | Buyer saw «Reserva aceite…» during live/gravado (pre-existing hold) |
| F-309-001 tip sheet | **PASS** | Gorjeta→Pagar Stripe TEST completed 2026-12-06 |
| F-309-001 tip settle/wallet | **PASS** | tip `b7bfbd77` completed · wallet **14.72** · #36 `edge_stripe_api` |
| F-309-004 guest PDP | **PASS** | Guest Chrome Hub `?tab=marketplace` → tap Pattex card → **Detalhe** ficha (`guest_pdp_ficha_from_card.png`); title/price/CTAs; no login |
| F-309-005 carrier enviado | **PASS** | Order `65a3bde8` **enviado** (device 3111) |
| F-309-006 gesto | **PASS** | Natural cron · sample `d896fe22…` concluido |
| F-A4-301-003/004 device stock | **PASS** | 2026-12-06: prep mark No directo → live `2fe4a32b` Catálogo shows QA2953 **Disp: 3** + DRAFT **Disp: 2** ↔ BD; ended immediately (`stock3_catalog_live.png`). Prior empty-aviso superseded. |
| RT-F-A4-297-001 chat stale | **PASS** | while-open device 3111: LRR `5ac472b3` → «Reserva recusada» @~18s (`A3_311_RT297_WHILE_OPEN`) |
| AD-311 catalog / no-showcase | **PASS** | Anon `hub_products_public` + `batata_resolve_handle` for `ua678e7cc32` (`hub_published=false`); guest Hub marketplace+profile show Pattex/Aztech; App Marketplace same cards |
| AD-311 no-handle | **N/A** | PROD: **0** catalog sellers without handle (reconfirm 2026-12-06 · `A3_311_AD31103_NO_HANDLE.json`) |
| App↔Hub parity (QA276 V2) | **PASS** | Guest Hub `/fleahub/qa2971s242873` shows QA2953 · App Marketplace same · anon API match |
| Cross publish / pay REG-311 | **PASS** | tips+reservas+pay+publish pack `A3_311_REG_CROSS_PUBLISH.json` · tip settle PASS · order `65a3bde8` enviado · QA2953 on Hub |

## Controlled lives this window

1. `3f31b93f-7409-4ccc-bc70-e5b895d298da` — earlier tip/live-end · ended  
2. `f04708f4-1868-4e99-a946-816eb39842db` — stock attempt · ended  
3. `44d5021b-938c-4e87-a11a-3904127baefc` — stock empty-aviso · ended  
4. `2fe4a32b-1127-439d-aa9d-a3823f6e1e70` — stock Catálogo Disp PASS · ended immediately  
5. `d9fa5df4-a0a6-42d1-ba8f-4294f77e19f5` — tip settle · ended  
**Scan:** active lives = **0**

## Human actions

None open for A3 gaps. Tip Stripe TEST already completed. **NO-GO** comercial remains.

## Artefacts paths

- `C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-311\provas\fleaber-3110-release.apk`
- `C:\Users\Casa\Desktop\Fleaber\fleaber\00-fleahub-zips\311-work\a3-evidence\` (install, hub meta, shots, uia, probe JSON)
- Guest: `shots/guest_tab_marketplace.png`, `guest_pdp_ficha_from_card.png`, `guest_profile_no_showcase_path.png`, `guest_profile_qa276v2.png`
- RT-297: `shots/app_buyer_chat_rt297.png`, `app_buyer_chat_rt297_after_reject.png`, `app_buyer_chat_rt297_reenter.png`
