# 244.2 — Publicação FleaHub

## Antes
- Stamp público: `237-mission-hub-basehref-fix-20261112`
- version.json build_number: **2045**
- manifest.json: **404**
- stripe-success: **404**
- Backup FTP: `00-fleahub-zips/_backup_ftp_pre_244_2_hub_20261112_180106` (139 ficheiros)

## Publicado
- Stamp: `244.2-hub-publish-20261112`
- version.json: build **2048**
- manifest.json: **200**
- hub.html: redirect sem mensagem FTP
- stripe-success/: **200**
- Build: `flutter build web --release --base-href=/fleahub/` + dart-defines PROD
- FTP: `/www/fleahub` (126 ficheiros) + extras site root

## Verificação
- HTTP 200: `/fleahub/`, index, version, stamp, manifest, main.dart.js, hub.html, stripe-success
- Browser: shell FleaHub carrega (Voltar, Diretos, Marketplace, saco, encomendas)

## Fora de âmbito
- APK 2048 intocada no device
- Stripe LIVE / DPD comercial OFF
