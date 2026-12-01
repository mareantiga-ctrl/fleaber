# SAFE REPRO SCENARIOS — Missão 245 (somente leitura / Stripe TEST)

## S1 — pago + refund_id (P0)
```
GET /rest/v1/orders?status=eq.pago&stripe_refund_id=not.is.null&select=id,amount_paid_cents,stripe_refund_id,stock_units_applied,shipping_modality
```
Esperado pós-244.1 completo: `[]`. Observado: 1 row `a10eae79-…`.

## S2 — attempt vs order Stripe
```
GET attempts?id=eq.47940651-2231-4b8e-b278-fab4ce62a027
GET orders?checkout_attempt_id=eq.47940651-2231-4b8e-b278-fab4ce62a027
```
Comparar status attempt vs pi_/cs_/status order.

## S3 — zombie holds + held_qty
```
GET holds?status=eq.active&released_at=not.is.null
RPC batata_product_held_qty(p_product_id=…)
```
Ler `batata_product_held_qty`: active∧expires_at>now sem filtro released_at.

## S4 — S2H sem morada
```
GET orders?shipping_modality=eq.shop_to_home&delivery_line1=is.null&status=eq.pago
```

## S5 — quote isolation (service_role)
```
RPC batata_commerce_quote_shipping_cents
  hand → 0
  DPD + modality hand → modality_method_mismatch
  pickup sem ref → pickup_point_required
  DPD sem modality → missing_modality
  DPD S2S + shipping_weight_kg → 299 (banda)
```

## S6 — peso delta órfão
```
GET orders?shipping_delta_status=eq.pending&status=eq.pago
```
Cruzar com attempt.status.

**PROIBIDO nestes cenários:** criar refund LIVE, marcar orders, drenar queue com side-effects destrutivos, DPD label comercial.
