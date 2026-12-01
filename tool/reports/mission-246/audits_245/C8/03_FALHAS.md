# FALHAS — Missão 245 C8 (cego financeiro/arquitectura)

Classificação: **NOVA** | **REGRESSÃO** | **CONHECIDA/RESIDUAL** · P0–P3

## NOVAS (não cobertas mecanicamente pela 243 / gap pós-244)

### F-245-N01 · P0 · pago + stripe_refund_id sem terminal reembolsado
- **O quê:** Order `a10eae79-…` status=`pago`, amount_paid=1061, `stripe_refund_id=re_3Uat8n…`, stock_units_applied=1, wallet_release=null, stripe_refunded_at=null.
- **Porquê:** `refund-order` grava `stripe_refund_id` antes do finalize (fase «iniciado»). Se finalize não corre/completa, fica pago+reembolso. Heal 94410 só migra `cancelado`→`cancelado_reembolsado`, **não** `pago`+refund.
- **Impacto:** UI/ops tratam como venda paga; comprador já reembolsado; stock consumido; risco de envio DPD sobre encomenda reembolsada; seller pode ver saldo esperado incorrecto.
- **Prova:** RO76, RO71_s2h, refund-order/index.ts ~535; notify-dispatch comenta o gap.
- **Variantes:** qualquer refund Stripe TEST/LIVE com falha pós-stamp; retries idempotentes que vêem refund_id e saem sem status fix.

### F-245-N02 · P1 · Attempt timed_out vs order com PI/CS/pago(+refund)
- **O quê:** Attempt `47940651-…` status=timed_out, pi/cs null no attempt; order ligada tem pi_+cs_+refund.
- **Porquê:** Expire actualizou attempt sem reconciliar Stripe ids da order (fila já processada / caminho timeout). GC `batata_expire_queue_gc_order_already_pago` só actua com linha open na expire_queue.
- **Impacto:** Reconciliação cron/Edge «cega» ao dinheiro real; relatórios por attempt subcontam pagos; retries de expire podem comportar-se mal.
- **Prova:** RO79, RO71_s2h.

### F-245-N03 · P1 · S2H pago sem morada
- **O quê:** 2 orders shop_to_home + delivery_line1/city/country null, status pago (uma com refund N01; outra `44bed8e6` pi_ presente, 641 cêntimos, ship 449).
- **Impacto:** Impossível criar expedição S2H válida; dinheiro cobrado (ou reembolsado) sem contrato de entrega.
- **Prova:** RO82, RO11d.

### F-245-N04 · P1 · pago com amount_paid_cents NULL + stock aplicado
- **O quê:** 5 orders status=pago amount_paid null; destaque `e4af68b6` Pagamento na App, stock=1, attempt timed_out total_cents=1271, shipping_delta_status=pending (peso 1.5→5 kg).
- **Impacto:** Ledger financeiro impossível; delta de porte pendente sem pagamento registado; stock preso.
- **Prova:** RO17c, RO51, RO85.

### F-245-N05 · P1 · Hold status=active com released_at preenchido (+ janela phantom em held_qty)
- **O quê:** 6 holds active+released_at (attempts payment_abandoned, covers_guaranteed=false). held_qty conta `status=active AND expires_at>now()` **sem** `released_at IS NULL` → entre release e expiry o stock fica fantasma-reservado.
- **Agora:** expires_at já passou ⇒ held_qty=0 (sintoma latente).
- **Prova:** RO46, RO46b, RO48b; código 207 L255-261.

### F-245-N06 · P2 · Orphan pago payment_method=stripe sem pi_/cs_
- **O quê:** `710f89da` pago 399 cêntimos, method stripe, sem ids Stripe, articles/protection null, wallet null.
- **Impacto:** Irreconciliável com Stripe; possível falso positivo de receita.
- **Prova:** RO10, RO36.

### F-245-N07 · P3 · Wallet lab balance≠Σtxs (−29.50 EUR)
- **O quê:** 1/30 wallets (h1132-test) balance 128.45 vs ledger 157.95. Txs todas de teste.
- **Impacto:** Baixo em produção real; mostra ausência de reconciliação contínua balance↔ledger.
- **Prova:** RO57c, RO73.

## REGRESSÕES
Nenhuma regressão P0 dos fixes 244 confirmada:
- Quote mismatch/pickup/missing_modality PASS (RO55c)
- Queue open=0 PASS
- cancelado+paid=0 PASS
- carrier ship0=0 PASS

## CONHECIDAS / RESIDUAIS (não retestar como «novas»)
- 242 P0-A dpd_service=hand CHECK (não reaberto; hand_dpd_hand=0)
- 243 N01/N02: mitigados; N01-expire residual agora é N02-245 (attempt vs order)
- Orphan wallet_transactions h1132-test (lab)

## Saturação
Hipóteses exploradas sem falha nova distinta: dup venda/order, paid≠articles+ship+prot (amostra 80), enviados sem tracking, payouts pending, bundles await null cents, wallet_neg, stuck attempts open, phantom holds live window=0 (só latente).
