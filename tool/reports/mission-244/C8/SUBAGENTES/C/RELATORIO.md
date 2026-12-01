# Subagente C — Reservas / stock / expiração / concorrência (CEGO)

## Locks

`batata_commerce_checkout_begin` (911 failclosed): `perform 1 from products … for update` por linha; revalidate `available`.  
Concurrent last-item: serializa por row lock — oversell directo improvável se ambos passam pelo mesmo begin.

## Holds

- Begin cria `active`.  
- Expire directo / after_stripe → `released`.  
- Complete → `consumed` antes de marcar pago (comentário anti double-debit).  
- One-shot GC `20261112090300` para timed_out/abandoned.

## Hipóteses

| Hipótese | Estado |
|----------|--------|
| Duas compras último artigo | Mitigado FOR UPDATE; não provado oversell nesta ronda |
| Pagamento após release hold | Possível se settle não verifica hold active / attempt timed_out |
| Holds active expires_at passado | Census expired=0 agora; in-flight active=4 com expires futuro |
| Double consume | Complete consome active only |

## P0–P3 (C)

- **P1** Paid/cancelado sem `stock_units_applied` / hold nunca `consumed`.  
- **P2** Dependência de crons one-shot vs contínuos para GC.
