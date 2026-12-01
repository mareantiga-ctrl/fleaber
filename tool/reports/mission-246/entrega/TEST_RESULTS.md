# Testes 246 (pré-PROD)

## Estáticos / código
| Teste | Resultado |
|-------|-----------|
| 94602 begin contém `, p_delivery` nas 2 calls revalidate | PASS (grep) |
| 94602 revalidate error case shipping_quote_failed | PASS |
| 94600 held_qty `released_at is null` | PASS |
| Flutter delivery_point_provider dpd_pickup | PASS |
| Hub redirect `/marketplace` | PASS (routes) |

## Runtime PROD
**Não executados** — STOP sem apply.

## Aceitação pós-GO (checklist)
- [ ] Pickup + PUDO → begin ok (sem invalid_shipping_method)
- [ ] Snackbar visível se falhar portes
- [ ] Hub marketplace mostra artigos listados (após 94600)
- [ ] JWT não reabre cancelado_reembolsado
- [ ] set_delivery_home em pago → already_paid
- [ ] dispute proof URL host PROD aceite
- [ ] hold released_at não incrementa held_qty
