# Matriz Android ↔ FleaHub — Missão 245

| Superfície | Android 2048 | Hub 244.2 | Veredicto |
|------------|--------------|-----------|-----------|
| Versão / stamp | APK 2048 instalada | version.json build 2048, stamp 244.2 | ALIGNED |
| Entrada Hub | n/a | `fleahub/` OK; `hub.html` FAIL | FAIL entrada |
| Marketplace catálogo | Artigos (Lagostina, etc.) | Vazio «Ainda não há…» | **DESYNC P0** |
| Pesquisa | Lagostina OK | Search bar existe; catálogo vazio | FAIL Hub |
| Rota Marketplace | Tab in-app | `#/marketplace` 404 | FAIL Hub |
| Checkout Pickup | UI picker OK; submit `invalid_shipping_method` | NOT_TESTED checkout web | FAIL Android |
| Checkout mão → Stripe TEST | Abre `cs_test_` | n/a | PASS caminho TEST |
| Encomendas Comprado | Reserva 87,71 + Pago 71,53 + cancelados | Só TESTE cancelados | **DESYNC P0** |
| Notificações | Lista + deep link Encomendas | Badge 98/99 Hub | PARCIAL |
| Saldo / carteira | Secção Vendas escondida sob nav | Saldo 0 € + verificar | Hub OK / Android BLOCKED UI |
| Gravados | Play + Back → Home | NOT_TESTED player web | PASS Android |
| stripe-success | n/a | 404 | FAIL Hub |
| Criar anúncio/direto | Sheet glass OK | «Novo anúncio» na sidebar | PASS UI |
