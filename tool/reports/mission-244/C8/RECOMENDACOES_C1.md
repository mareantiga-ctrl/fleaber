# Recomendações C1 — 243 C8 (não implementar aqui)

## P0

1. **Diagnosticar invoke Edge** `reconcile_stale_checkouts` (Vault URL/key, logs Deno, auth Bearer). Fila claimable manualmente ⇒ cron/HTTP path partido.  
2. **GC queue:** se attempt já `timed_out|cancelled` e sem cs_/pi_ em attempt+orders → `processed_at=now()` com reason `gc_terminal_no_stripe`.  
3. **Métrica gate:** `expire_queue_lag_seconds` / `open_count` no verify — install≠eficácia.

## P1

4. Estado terminal explícito para reembolsado (`refunded` / `cancelado_pago`) — não reutilizar `cancelado` com `amount_paid_cents>0` sem legenda.  
5. Invariante: settle/refund exige `stock_units_applied` ou hold `consumed` coerente; alertar divergências.  
6. Retestar independentemente P0-A/B/C do 242 (mão, bundle hostile, settle mode sticky) antes de qualquer GO.

## P2

7. Dashboard ops: attempts timed_out ainda em queue.  
8. Teste concorrência documentado 241 Fix-3: begin→session→expires→cron→pay.

## BATATA

Não remover fluxos PASS; não enfraquecer RLS; sem LIVE/DPD comercial neste handoff.
