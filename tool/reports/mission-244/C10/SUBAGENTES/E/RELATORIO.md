# Subagente E — Hub / carteira / vendedor / visual

**Missão:** 243-C10 (auditoria cega)  
**Papel:** superfície pública Hub + consistência visual (HTML/stamp)  
**ROOT:** `C:\Users\Casa\Desktop\Fleaber\fleaber`  
**Data UTC prova:** 2026-11-12 ~15:42–15:45  
**Modo:** HTTP (+ browser opcional). **Sem adb.** Sem alterações de código.  
**Blind:** 239–242 não lidos.

## Método

1. `GET`/`HEAD` HTTPS a `https://fleaber.pt/fleahub/FLEABER_BUILD_STAMP.txt`, `version.json`, `index.html` e assets relacionados.
2. Browser Cursor em `/fleahub/` e `hub.html` (snapshot + screenshot).
3. Provas em texto: `PROVAS/SE_*.txt` (+ PNGs SE_12/SE_13).

## Hub stamp

| Campo | Valor |
|-------|-------|
| STAMP | `237-mission-hub-basehref-fix-20261112` |
| NOTE | `hub-basehref-/fleahub/;apk-2047;no-stripe-live` |
| DATE | `2026-11-12T10:51:45Z` |
| APK (declarado no stamp) | `1.0.0+2047` |
| BASELINE_ZIP | `236.5+basehref` |

**Prova:** `PROVAS/SE_01_stamp.txt`

## base href

- `<base href="/fleahub/">` presente em `/fleahub/` e `/fleahub/index.html`.
- Alinhado com `NOTE=hub-basehref-/fleahub/` no stamp.
- `meta name="fleaber-build"` = mesmo ID do stamp (`237-mission-hub-basehref-fix-20261112`).
- Bootstrap cache-bust: `flutter_bootstrap.js?v=237`.

**Prova:** `PROVAS/SE_03_index.html.txt`, `SE_04_index_signals.txt`, `SE_07_stamp_vs_version_compare.txt`

## version.json

```json
{"app_name":"fleaber","version":"1.0.0","build_number":"2045","package_name":"fleaber"}
```

- Stamp declara APK `1.0.0+2047`; `version.json` ainda `2045` → **divergência documentada** (não inventar alinhamento).

**Prova:** `PROVAS/SE_02_version.json.txt`, `SE_07_stamp_vs_version_compare.txt`

## Superfície pública — notas

### A) Flutter Hub (`/fleahub/`) — OK shell

- HTTP 200; `main.dart.js`, `flutter_bootstrap.js`, `hub_seo_bootstrap.js`, favicon e `Icon-192.png` OK.
- SEO shell: title/OG «Live shopping e marketplace em Portugal.»; robots default `noindex,nofollow` (bootstrap SEO sobrescreve em rotas publicadas).
- Theme-color shell: light `#f1f4f8` / dark `#1d2428`.
- Browser: UI FleaHub carregou — header teal, search, Explorar (Diretos/Marketplace/…), empty state «Ainda não há diretos nem artigos no Marketplace.», rail saco/encomendas/pagamentos (Visa·MC·MB WAY), badge «EM BREVE NO Google Play».
- Sessão browser aparenta autenticada (notificações + encomendas canceladas) — **não** usada para auditar carteira/studio vendedor neste passe.

**Prova:** `SE_05_asset_probe.txt`, `SE_12_browser_hub_explore.txt`, `SE_12_fleahub_browser.png`

### B) Landing marketing (`fleaber.pt/` + `hub.html`)

- Root `fleaber.pt/`: title «Fleaber — Marketplace ao Vivo»; links «FleaHub» → `hub.html` (não deep-link directo só a `/fleahub/` no nav principal).
- `hub.html`: chrome marketing OK (nav, handle `fleaber.pt/…`, Abrir perfil / Directo), mas **embed falha**: «Não foi possível carregar o FleaHub.» + hint FTP — apesar de `/fleahub/index.html` e `main.dart.js` existirem (200).

**Prova:** `SE_06_root_landing_signals.txt`, `SE_11_public_surface_urls.txt`, `SE_13_hub_html_embed_fail.txt`, `SE_13_hub_html_embed_fail.png`

### C) Assets / PWA

- `manifest.json` referenciado no `index.html` → **HTTP 404**.
- `assets/AssetManifest.json` 404; `AssetManifest.bin` / `.bin.json` 200 (formato Flutter actual — esperado).
- Stamp na raiz `fleaber.pt/FLEABER_BUILD_STAMP.txt` → 404 (stamp só sob `/fleahub/`).

## Consistência visual (HTML/stamp + browser público)

| Sinal | Observação |
|-------|------------|
| Marca | «Fleaber» / «FleaHub» coerente no shell e marketing |
| Cor accent | Teal no header/tabs/botões (browser) |
| Empty state Hub | Copy PT clara; layout desktop 3 colunas |
| Stamp ↔ meta build | Match exacto |
| Stamp ↔ version.json | **Mismatch** build 2047 vs 2045 |
| Marketing ↔ Flutter Hub | **Ruptura** no embed `hub.html` |

## Carteira / vendedor

**BLOCKED** neste subagente (ver secção abaixo): fluxos autenticados de carteira e painel/studio vendedor não foram exercidos de propósito (sem adb; device de outros agentes; sem login forçado).

## BLOCKED (login / device)

| Item | Motivo |
|------|--------|
| Carteira (saldos, levantamentos, histórico) | Requer login + UI autenticada; sem device/adb |
| Studio / área vendedor (criar anúncio, stock Hub seller, wallet seller) | Device + sessão vendedor |
| Paridade visual mobile APK 2047 vs Hub web | Sem adb / sem telemóvel neste agente |
| Empty marketplace/diretos — causa de dados | Pode ser ambiente/dados; não auditado BD |
| Notificações «70» / encomendas na sessão browser | Sessão partilhada do browser IDE — não atribuída a teste controlado |

## Resultado parcial Subagente E

| Área | Resultado |
|------|-----------|
| Stamp Hub 237 + basehref `/fleahub/` | **PASS** |
| Meta `fleaber-build` = stamp | **PASS** |
| Shell Flutter `/fleahub/` carrega | **PASS** (com empty state conteúdo) |
| `version.json` vs APK stamp | **FAIL / aviso meta** (2045 ≠ 2047) |
| `manifest.json` | **FAIL** (404) |
| Embed marketing `hub.html` | **FAIL** |
| Carteira / vendedor / visual mobile | **BLOCKED** |

## Ficheiros entregues

- `RELATORIO.md` (este)
- `FALHAS.md`
- `PROVAS/SE_01` … `SE_13` (txt + png onde aplicável)
