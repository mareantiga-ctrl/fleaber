# Causas-raiz 246

## 1. Holds zombi → Hub marketplace vazio
`commerce_checkout_holds` com `status=active` e `released_at` set.
`batata_product_held_qty` somava esses holds.
`batata_product_hub_sellable` = stock − held → 0.
Android lista `products` com `list_on_marketplace` **sem** hub_sellable.
→ Mesma BD, catálogos diferentes (C10-F245-03 + C8-N05 + D10-F004).

## 2. Pickup silencioso
`FleaberCommerceCheckout.begin` envia `p_delivery` com PUDO.
`batata_commerce_checkout_begin` chamava `revalidate(lines, method, null, guest)` **sem** delivery.
Quote pickup sem ref → exception.
`revalidate` mapeava **qualquer** exception para `invalid_shipping_method`.
UI: humanize fraco + sheet → sintoma «botão partido» (C10-F245-01).

## 3. Terminal refund incompleto
`refund-order` grava `stripe_refund_id` antes do finalize.
Se finalize falha → `pago` + refund (C8-N01).
Heal 94410 só cobria `cancelado`→`cancelado_reembolsado`, não `pago`.

## 4. Reopen pós-94410
Guard no_reopen só `cancelado`/`cancelled`.
Novo status `cancelado_reembolsado` reabrível por JWT (C6-F-012).

## 5. Delivery pós-pago
`batata_set_order_delivery_home` só verificava snapshot_at, não status pago (C6-F-013b).
