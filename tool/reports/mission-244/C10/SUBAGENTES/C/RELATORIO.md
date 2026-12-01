# Subagente C — Checkout / pagamentos / entregas / pós-compra

**Missão 243-C10** · APK 2047 · Blind

## Resultados

| ID | Item | Resultado | Prova |
|----|------|-----------|-------|
| C-01 | Detalhe → Comprar agora → sheet Checkout | **PASS_REAL** | `SC_10*`, `SC_11_checkout_sheet*` |
| C-02 | Morada QA no checkout | **PASS_REAL** | Rua QA 10 / 1050-001 Lisboa |
| C-03 | 3 modos envio (casa / Pickup / mão) | **PASS_REAL** | Casa **4,49 €** · Pickup **2,99 €** · mão 0,00 € |
| C-04 | Seguro Fleaber copy | **PASS_REAL** | 0,65 € + 5% |
| C-05 | Confirmar → Stripe TEST (mão / Lagostina) | **PASS_REAL** | Stripe aberto + **João pagou TEST** · chat «Comprado! … 71,53 €» · artigo «Vendido» (`SC_28*`, `SC_30*`) |
| C-05b | Confirmar sku-main (Pickup) | **FAIL** | Stock «indisponível» no log; UI sem snackbar (`SC_23*`) · copy log aponta Encomendas mas lista sem pendente retómavel |
| C-06 | Compra histórica 13,25 € Ana Marques | **PASS** (ref.) | Chat «Comprado! … Seguro Fleaber · 13,25 €» (`SB_07*`) — não substitui teste novo |
| C-07 | Chat cancelamento Lagostina | **PASS_REAL / AVISO** | «Pedido de cancelamento: o comprador deseja anular…» (`SC_05b*` / XML Mariana) |
| C-08 | Entrega / reembolso E2E | **NOT_TESTED** | Depende de C-05 |

## Nota de preço envio

Nesta ronda: casa **4,49 €** / Pickup **2,99 €** (diferente de valores 5,99 / 3,49 vistos em auditorias anteriores na mesma app — documentar na comparação histórica **após** congelar o relatório cego).
