# Missão 245 C8 — Mapa de estados (pós 244/244.1)

Baseline: APK 2048 · Hub 244.2 · PROD bpmpkzwnrbmuqnhgdscf após migs 94400–94410.

## Máquinas principais

### A. Checkout attempt
created → sealed/awaiting_payment → payment_processing → payment_succeeded | timed_out | payment_abandoned | payment_failed_technical | cancelled

Invariantes:
- payment_succeeded ⇒ cs_ e/ou pi_ no attempt (ideal) OU em orders ligadas
- timed_out/abandoned ⇒ holds não active (status released/consumed) OU expires_at passado
- Expire queue processed_at NOT NULL para attempts terminais sem Stripe (GC 94402)

### B. Holds
active → released | consumed
Campos: released_at, consumed_at, expires_at, covers_guaranteed

Invariante quebrável (N05): status=active ∧ released_at≠null (status mente).
held_qty (207): soma holds com status=active ∧ expires_at>now() ∧ covers_guaranteed=false — **ignora released_at**.

### C. Order (comércio)
reserva_pendente/pendente/reservado/aguarda_* → pago → enviado → entregue → concluido
Ramos: cancelado | cancelado_reembolsado (244.1) | devolvida | disputa_*

Invariantes dinheiro:
- status=pago ⇒ amount_paid_cents>0 (quebrado N04)
- stripe_refund_id=re_* ⇒ status∈{cancelado_reembolsado,devolvida} (quebrado N01: ainda pago)
- shipping_modality=shop_to_home ∧ status∈{pago,enviado} ⇒ delivery_line1/city presentes (quebrado N03)
- Attempt da order: se order.pago+pi_ ⇒ attempt não deve ficar timed_out sem backfill (quebrado N02)

### D. Wallet
wallets.balance ⟷ Σ wallet_transactions.amount
levantamento / venda / gorjeta_recebida
Payout: wallet_payout_ledger (vazio na amostra) + Edge reconcile_pending_payouts enabled

### E. Envio
hand (method) ⇒ shipping_cents=0
pickup/carrier ⇒ quote DPD com ref/weight
S2S ⇒ delivery_point_ref; S2H ⇒ morada

## Transições financeiras críticas
1. begin → hold+attempt+order rascunho
2. CPI/Checkout Session Stripe TEST → webhook → order.pago + stock_units_applied
3. expire reconcile ↔ Stripe (não cancelar pago)
4. refund-order: grava stripe_refund_id cedo → finalize → cancelado_reembolsado
5. concluido/entregue → wallet release seller
6. levantamento → ledger + balance

## Pós-244 (fechados vs 243)
- Expire queue open: 0 (era ~35) — N01-243 CLOSED
- cancelado+paid+refund: 0; cancelado_reembolsado: 1 — N02-243 CLOSED parcialmente (gap pago+refund)
- Quote hand/modality/pickup fail-closed — ver RO55*
