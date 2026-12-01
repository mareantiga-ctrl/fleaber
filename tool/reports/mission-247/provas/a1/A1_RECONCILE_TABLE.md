# A1 — Reconciliação financeira (RO)

- Gerado: 2026-11-13T07:26:50.121172+00:00
- Stripe sk_test: **NÃO** (`missing_sk_test_credman_and_env`)
- Ambiente DB: PROD RO `bpmpkzwnrbmuqnhgdscf`

| Caso | Encomenda | Discrepância | Evidência Stripe | Correção proposta | Risco | Estado |
|------|-----------|--------------|------------------|-------------------|-------|--------|
| C8-N01 | a10eae79… | status=pago + stripe_refund_id set; stripe_refunded_at null; wallet_release null | BLOCKED_EXTERNAL_EVIDENCE: missing sk_test (CredMan/env); DB truth only | IF Stripe refund succeeded: set status=cancelado_reembolsado, stripe_refunded_at | HIGH — may ship refunded order / seller expects funds | BLOCKED_EXTERNAL_EVIDENCE |
| C8-N02 | a10eae79… | attempt timed_out with null PI/CS while linked order has PI/CS/refund | BLOCKED_EXTERNAL_EVIDENCE: sk_test missing | Mirror order.stripe_* onto attempt when order already paid/refunded; set attempt | MED — cron/report blind to real money | BLOCKED_EXTERNAL_EVIDENCE |
| C8-N03 | 44bed8e6… | shop_to_home pago with delivery_line1/city/country null | BLOCKED_EXTERNAL_EVIDENCE: sk_test missing | Do NOT invent address. Ops: contact buyer OR refund. Code: 94601 blocks post-pay | HIGH ops — cannot ship; money collected | BLOCKED_HUMAN_ACTION |
| C8-N04 | e4af68b6… | pago with amount_paid_cents NULL | needs sk_test per-PI amount | Classify: Pagamento na App / hand → set amount from attempt.total_cents; stripe  | MED — ledger incomplete | BLOCKED_EXTERNAL_EVIDENCE |
| C8-N04 | df9e422c… | pago with amount_paid_cents NULL | needs sk_test per-PI amount | Classify: Pagamento na App / hand → set amount from attempt.total_cents; stripe  | MED — ledger incomplete | BLOCKED_EXTERNAL_EVIDENCE |
| C8-N04 | 70652ca0… | pago with amount_paid_cents NULL | needs sk_test per-PI amount | Classify: Pagamento na App / hand → set amount from attempt.total_cents; stripe  | MED — ledger incomplete | BLOCKED_EXTERNAL_EVIDENCE |
| C8-N04 | 733e160b… | pago with amount_paid_cents NULL | needs sk_test per-PI amount | Classify: Pagamento na App / hand → set amount from attempt.total_cents; stripe  | MED — ledger incomplete | BLOCKED_EXTERNAL_EVIDENCE |
| C8-N04 | a3463c27… | pago with amount_paid_cents NULL | needs sk_test per-PI amount | Classify: Pagamento na App / hand → set amount from attempt.total_cents; stripe  | MED — ledger incomplete | BLOCKED_EXTERNAL_EVIDENCE |

## Bloqueio Stripe

Falta credencial `sk_test` local (CredMan só tem `FleaberStripeSecretLive`).
Deploy de Edge probe **proibido** nesta missão (STOP PROD Edge).
Classificação: `BLOCKED_EXTERNAL_EVIDENCE` até existir `FleaberStripeSecretTest` ou GO para probe.

