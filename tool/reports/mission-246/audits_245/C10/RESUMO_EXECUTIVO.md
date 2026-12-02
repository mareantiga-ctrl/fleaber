# Resumo executivo — Missão 245 C10

Auditoria cega ultraprofunda de experiência real em **APK 2048** (TCL) e **FleaHub 244.2** (browser). Sem fixes, sem publish, sem pagamentos LIVE.

## Em uma frase
**NO-GO:** Pickup está partido no servidor (sem erro na UI), e o Hub não mostra o mesmo catálogo nem as mesmas encomendas que a app.

## Top 5 falhas novas / activas
1. **Pickup** escolhe loja → Confirmar → `invalid_shipping_method` silencioso.
2. **Hub Marketplace vazio** enquanto Android lista artigos.
3. **Hub Encomendas** sem Lagostina paga/reservada visível na app.
4. **`hub.html`** ainda mostra erro FTP.
5. **`#/marketplace`** dá 404.

## O que melhorou desde a 243
- Back a partir de GRAVADO volta ao Início.
- Notificação de reserva pendente abre Encomendas.
- `version.json` / `manifest` alinhados com 2048 / 244.2.

## Entrega
ZIP `00-fleahub-zips/245-C10-experiencia-real-profunda.zip` + SHA-256.
