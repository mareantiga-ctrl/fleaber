# Subagente A — Preços, descontos, conjuntos, proteção

## Método
Probe SQL `prod_probe_A_prices.py` + leitura estática CPI bundle guards (pós-fase cega).

## Resultados
- Proteção Fleaber: SQL = indep half-up `65+0.05*(items+ship)` em 7/7 casos.
- Money-guard: `price_total`, `contract_unit_cents`, `amount_paid_cents`, `shipping_cents_charged`, `funds_hold_until` cobertos.
- Attempts recentes: arith items+ship+prot = total; sum_paid = total.
- Bundle: `batata_bundle_seller_confirm_quote` fail-closed `bundle_total_below_catalog` (hostile `total_eur`).
- Mismatches por linha em orders antigas: artefactos de bag (Σ attempt OK) / legado — não P0 novo.

## Achados próprios
Nenhum P0/P1 novo neste domínio. Ver OK-FEE / OK-BUNDLE na matriz.
