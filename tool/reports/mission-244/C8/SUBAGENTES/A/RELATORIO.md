# Subagente A — Máquinas de estados e invariantes (CEGO)

Fonte: código `supabase/migrations`, `supabase/functions`, Dart checkout. Sem leitura 239–242.

## Estados attempt

```
drafted → payment_started_valid → payment_processing → payment_succeeded
                                 ↘ timed_out / payment_abandoned / failed
```

Disparadores: `batata_commerce_checkout_begin`, CPI/webhook settle, `batata_expire_stale_commerce_checkouts`, `batata_expire_commerce_attempt_after_stripe`.

## Estados hold

`active → released | consumed`  
Invariante I-HOLD-01: active ∧ expires_at&lt;now sem Stripe ⇒ deve libertar.  
Sweep one-shot em `20261112090300_*` + expire directo.

## Estados order (extract)

`reserva_pendente → pago → … → enviado → concluido` / `cancelado`  
Problema: `cancelado` sobrecarrega abandono **e** pós-reembolso com `amount_paid_cents>0`.

## Invariantes

| ID | Invariante | Risco actual |
|----|------------|--------------|
| I-SHIP-01 | cents cobrados ≡ modalidade ≡ PUDO/morada | Mitigado begin dual-key (902); residual histórico |
| I-ATT-ORD-01 | PI/cs em order ⇒ espelho em attempt | Gap CPI histórico; mirror comentado no CPI |
| I-PAY-01 | amount_paid>0 ⇒ status pago/refunded explícito ≠ cancelado genérico | **Violado** amostra PROD |
| I-EXP-01 | fila expire processada ou GC se attempt já terminal | **Violado** 35 rows |
| I-STOCK-01 | pago ⇒ stock_units_applied ou hold consumed | Amostra paid/cancelado com stock null |

## Transições inválidas / órfãos

1. attempt `timed_out` + order `cancelado` + `amount_paid_cents>0` + refund + hold released + stock null.  
2. expire_queue `needs_stripe_terminal_reconcile` enquanto attempt já `timed_out` sem IDs Stripe.  
3. Complete off-platform rejeita `timed_out` (`attempt_expired`) — bom; settle Stripe deve espelhar.

## P0–P3 candidatos (A)

- **P0** I-EXP-01 fila órfã não drenada.  
- **P1** I-PAY-01 cancelado+pago.  
- **P2** overload semântico de `cancelado`.
