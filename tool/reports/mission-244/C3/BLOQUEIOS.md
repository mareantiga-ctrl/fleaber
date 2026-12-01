# BLOQUEIOS — C3-243

## Impedem GO

| ID | Motivo | Owner |
|----|--------|-------|
| BLK-BUNDLE-QUOTE | C4 confirm-quote não persiste cents; CPI 400 | C1 |
| BLK-A5-UI | Jornada Stripe TEST na app incompleta | João + C1 |
| BLK-NO-GO | STOP comercial da missão | Produto |

## Já não bloqueiam (fechados na adenda)

| ID | Nota |
|----|------|
| ~~lista Comprado 13,25€~~ | PASS no TCL (`geral+c3a199220437`) |
| ~~E03 refund 404~~ | 404 de aplicação, edge vivo |
| ~~E05 begin sig~~ | OK com `p_payment_rail=stripe` |

## Avisos

| ID | Motivo |
|----|--------|
| BLK-STRIPE-SUCCESS-404 | Return URL 404 |
| BLK-NOTIF-PAID | Sem `order_paid_*` na janela da order baseline |
| BLK-GOTRUE-SMTP | Recover enum / SMTP |
| BLK-MIG-LEDGER | schema_migrations app ausente |
| BLK-EXPIRE-QUEUE | expire_queue_open=35 |

## Humano

Ver `PEDIDO_HUMANO_JOAO.md` — **só A5 Stripe TEST** (e Hub opcional mesma conta).
