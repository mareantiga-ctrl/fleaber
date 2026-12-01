# Subagente E — Cron / recuperação / reconciliação (CEGO)

## Schedulers

- SQL cron: `batata_expire_stale_commerce_checkouts` (jobid 7) — verify OK.  
- Edge config: `reconcile_stale_checkouts`, `reconcile_pending_payouts` enabled `*/5` + vault secrets.  
- verify_cron_jobs aliases (936) — OK superficial.

## Predicado Stripe (código actual)

`v_has_stripe` = session/PI no **attempt** OU cs_/pi_ na **order** (`20261112093500`).  
Já **não** usa `status=payment_processing` sozinho (`901`).

## Falha sistémica observada (PROD)

1. `commerce_checkout_expire_queue` com **35** rows `processed_at=null`, reason `needs_stripe_terminal_reconcile`, enqueued ~08:11Z.  
2. Amostra 10 attempts: **todos `timed_out`**, **0** com Stripe IDs.  
3. `batata_expire_queue_claim` **funciona** (service_role) — prova que a fila é claimable.  
4. Apesar de Edge job enabled desde 07:21, fila **não drenada** durante horas → invoke Edge / auth / runtime falha silenciosa OU loop mark_error sem processed_at.  
5. Zombies holds expired = 0 (expire SQL directo OK); a **compensação Stripe-queue** é o buraco.

## Cascata

Expire enfileira → Edge não processa → rows eternas → claim backlog → confusão ops; attempts já timed_out nunca saem da fila (falta GC `processed_at` quando terminal sem Stripe).

## P0–P3 (E)

- **P0** Reconcile stale checkouts não drena fila (disponibilidade/compensação).  
- **P1** Falta GC de queue para attempts já `timed_out` sem IDs.  
- **P2** Dual schedulers (SQL expire + Edge) sem métrica de lag.
