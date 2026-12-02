# Correções 244.1 (fecho pendentes)

## A — Estados financeiros
- Migração `94410`: estado `cancelado_reembolsado` + heal encomenda cancelada com PI/refund.
- Expire residual: reconcile sem cancelar pagamentos válidos (fila open → 0 nas provas).

## B — Pickup
- `product_details_page_widget.dart`: `effectiveShipping` → `dpd_pickup` quando modo Pickup.
- `live_bag_checkout_sheet.dart`: idem.
- `bundle_accepted_checkout_sheet.dart`: idem em update order + pay direct.
- Modalidades casa / Pickup / mão preservadas; tarifas não alteradas.
- SQL `94403` (is_pickup) já em PROD (missão 244).

## C — Marketplace
- Home `IndexedStack`: `IgnorePointer` + `ExcludeSemantics` + `TickerMode` no tab inactivo (cartão já não abre GRAVADO).
- Placeholders / copy C10 nos cartões preservados.

## D — Android / Hub in-app
- H-01…H-05: código 244 mantido (notifs, ListaConversas, hitboxes, seek VOD, Back PopScope).
- Gravados filtro alinhado.
- FleaHub inesperado: causa principal = overlay Marketplace; CTA Visitar permanece intencional.

## E — Hub (preparado, NÃO publicado)
- `deploy/fleaber_pt/fleahub/version.json` → build **2048**
- `deploy/fleaber_pt/fleahub/manifest.json` canónico
- `website/hub.html` → redirect `/fleahub/` sem mensagem FTP
- `deploy/fleaber_pt/stripe-success/index.html` → deep link app

## APK
- `pubspec.yaml` → `1.0.0+2048`
- Install TCL `JRK7AINR9DIJEQ8P` com `adb install -r` (sem wipe).
