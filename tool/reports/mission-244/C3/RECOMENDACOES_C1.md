# RECOMENDAÇÕES C1 — pós C3-243

1. **P0 — Conjuntos confirm-quote:** garantir que `batata_bundle_seller_confirm_quote` persiste `articles_cents`, `shipping_cents`, `protection_cents`, `grand_total_cents`, `quote_fingerprint`, `pay_expires_at` na BD; CPI só após row coerente; prova E2E TEST begin→quote→pay→webhook.
2. **P1 — Notificações pós-pago:** emitir `order_paid_*` (buyer/seller) na settle; regressão na baseline `d896fe22`.
3. **P1 — `fleaber.pt/stripe-success`:** publicar rota/Hub redirect sem 404.
4. **P1 — A5 device:** fechar Encomendas Comprado na conta buyer real + checkout Stripe TEST na app (João).
5. **P2 — GoTrue SMTP/recover:** fechar enum 500 vs 200 (F-085).
6. **P2 — Edge health `refund-order`:** alinhar slug/deploy vs caminho B05 que PASS com auth.
7. **P2 — PostgREST signature:** documentar overload canónico de `batata_commerce_checkout_begin` para clientes.
8. **Não reabrir:** hand `dpd_service=null`, verify_cron aliases, coerção INSERT bundle — manter e cobrir com CI.

**STOP:** sem Stripe LIVE, DPD comercial, publicação APK/Hub, mutação legado financeiro.
