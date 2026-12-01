# Subagente E — Falhas / avisos / bloqueios

Missão 243-C10. Sem adb. Sem código alterado. Blind 239–242.

## FAIL

### E-F1 — `version.json` desactualizado face ao stamp

- **Esperado:** coerência stamp `APK=1.0.0+2047` ↔ `version.json` `build_number`.
- **Visto:** `build_number":"2045"` em `https://fleaber.pt/fleahub/version.json`.
- **Prova:** `PROVAS/SE_02_version.json.txt`, `SE_07_stamp_vs_version_compare.txt`.
- **Impacto:** meta de versão pública engana diagnóstico «que build está no Hub».

### E-F2 — `manifest.json` 404

- **Esperado:** `index.html` liga `rel="manifest" href="manifest.json"` → ficheiro servido.
- **Visto:** HEAD/GET `https://fleaber.pt/fleahub/manifest.json` → 404.
- **Prova:** `PROVAS/SE_05_asset_probe.txt`, `SE_04_index_signals.txt`.
- **Impacto:** PWA/install metadata incompleta no Hub web.

### E-F3 — Marketing `hub.html` não carrega FleaHub embutido

- **Esperado:** página «FleaHub — Fleaber» mostra/explora Hub (ou redirecciona limpo).
- **Visto:** «Não foi possível carregar o FleaHub.» + instrução FTP; link «Abrir directamente: fleaber.pt/fleahub/».
- **Contraste:** `https://fleaber.pt/fleahub/` HTTP 200 com `index.html` + `main.dart.js` presentes.
- **Prova:** `PROVAS/SE_13_hub_html_embed_fail.txt`, `SE_13_hub_html_embed_fail.png`, `SE_11_public_surface_urls.txt`.
- **Impacto:** utilizador que chega via nav do site marketing vê Hub «partido» embora o path `/fleahub/` funcione.

## AVISO

### E-A1 — Empty state Diretos/Marketplace no `/fleahub/`

- UI carrega; conteúdo «Ainda não há diretos nem artigos…».
- Pode ser dados reais vazios ou filtro/sessão — **não** classificado FAIL de deploy sem prova BD.
- **Prova:** `SE_12_browser_hub_explore.txt`, `SE_12_fleahub_browser.png`.

### E-A2 — `AssetManifest.json` 404

- Esperável se o build usa `AssetManifest.bin` (200 confirmado). Não tratar como FAIL de deploy Flutter actual; só ruído se alguém ainda pedir o JSON antigo.
- **Prova:** `SE_05_asset_probe.txt`, `SE_09_extra_assets_and_root_links.txt`.

## BLOCKED

| ID | Item | Bloqueio |
|----|------|----------|
| E-B1 | Carteira (comprador/vendedor) | Login + device; sem adb |
| E-B2 | Painel / studio vendedor | Device + sessão vendedor |
| E-B3 | Paridade visual APK 2047 vs Hub | Device TCL/Redmi; outros agentes |
| E-B4 | Auditoria números carteira ↔ BD | Fora de âmbito HTTP público |

## Não falhas (PASS relevantes)

- Stamp `237-mission-hub-basehref-fix-20261112` servido.
- `base href="/fleahub/"` correcto.
- `meta fleaber-build` = stamp.
- Shell Flutter em `/fleahub/` renderiza UI FleaHub no browser.
