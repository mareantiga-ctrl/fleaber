# Matriz de invariantes — Missão 245

| ID | Invariante | Severidade se quebrado | Estado 2026-11-12 | Prova |
|----|------------|------------------------|------------------|-------|
| INV-M1 | pago ⇒ amount_paid_cents>0 | P1 | FAIL (5 rows null) | RO17c |
| INV-M2 | stripe_refund_id=re_* ⇒ status cancelado_reembolsado\|devolvida | P0 | FAIL (1× pago) | RO76 |
| INV-M3 | pago+pi_/cs_ ⇒ attempt ≠ timed_out sem backfill | P1 | FAIL (a10eae79) | RO79,RO71_s2h |
| INV-M4 | S2H pago/enviado ⇒ morada | P1 | FAIL (2) | RO82 |
| INV-M5 | hold active ⇒ released_at IS NULL | P1/P2 | FAIL (6) | RO46 |
| INV-M6 | held_qty não conta holds released | P1 | FAIL (código ignora released_at) | held_qty 207 L255-261 |
| INV-M7 | expire_queue open claimable drenada | P0 | PASS (0) | RO01 |
| INV-M8 | cancelado + paid + refund ⇒ cancelado_reembolsado | P1 | PASS (0 cancelado) | RO09,RO13 |
| INV-M9 | carrier pago ⇒ shipping_cents>0 salvo free/hand | P1 | PASS (0) | RO03 |
| INV-M10 | modality hand + method DPD ⇒ quote reject | P0 | PASS | RO55c mismatch |
| INV-M11 | pickup sem ref ⇒ reject | P0 | PASS | RO55c |
| INV-M12 | wallet.balance = Σ txs | P2 | FAIL 1 wallet lab −29.50 | RO57c,RO73 |
| INV-M13 | wallet balance ≥ 0 | P0 | PASS | RO01 |
| INV-M14 | weight_delta pending sem attempt vivo | P2 | FAIL (e4af… timed_out) | RO85 |
| INV-M15 | pago stripe ⇒ pi_ ou cs_ | P1 | FAIL (1 orphan + legado) | RO10,RO36 |
