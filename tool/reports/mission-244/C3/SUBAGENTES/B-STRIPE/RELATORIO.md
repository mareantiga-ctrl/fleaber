# C3-243 SUBAGENTE B — Stripe/Pagamentos (auditoria cega)

**Gerado:** 2026-11-12T15:51:04.129352+00:00  
**Projecto PROD:** `bpmpkzwnrbmuqnhgdscf`  
**Tag:** `TESTE-C3-243-B`  
**Modo Stripe:** TEST only (`sk_test`)  
**Veredicto global:** **PASS**  
**Fonte:** `PROVAS/B00_results.json` (verdade actual)

## Resumo

| Métrica | N |
|---|---|
| PASS | 10 |
| PASS COM AVISO | 0 |
| FAIL | 0 |
| PARTIAL | 0 |

## Matriz

| ID | Status | Notas |
|---|---|---|
| B01_sk_test_probe | PASS | `{"prefix": "sk_test", "livemode": false, "whsec_len": 38}` |
| B00_auth | PASS | `{"buyer": "05641842-b943-48dd-9fb9-e01f745c45d6", "seller": "ee7dbdb2-d2e1-4538-800f-7546d72f064a"}` |
| B02_baseline_1325 | PASS | `{"classification": {"order_id": "d896fe22-d7f8-45ca-b2d8-a8bb494af541", "status": "pago", "amount_paid_cents": 1325, "seller_name": "Ana Marques", "shipping_method": "hand", "shipp` |
| B03_begin_mao | PASS | `{"primary": {"label": "mao", "http": 200, "body": {"ok": true, "mode": "authenticated", "status": "payment_processing", "order_ids": ["d7e52ca3-af58-4749-8ea6-0595aa81d8f9"], "expi` |
| B04_carrier_e2e | PASS | `{"order_id": "7e308b1d-654f-4461-ac7d-1ea04c629a98", "session": "cs_test_a0qwMSXy2tB5STEusIkWMVcZLwtnb28x8Mvzq92FTL4IPlyRnjFQJEkpLk", "amounts": {"cpi_amount": 1271, "amount_paid_c` |
| B05_refund | PASS | `{"r1": {"http": 200, "body": {"ok": true, "already_refunded": true, "idempotent": true, "refund_id": "re_3Ub0BVQnkWancGrp0IFiRuJI", "status": "cancelado", "stock_units_applied": nu` |
| B06_bundle | PASS | `{"total_cents": 1114, "items_cents": 700, "shipping_cents": 299, "order_ids": ["3444cb76-c141-4be3-91ca-d3e2724df51c", "9f49fed6-bc11-4b57-8bd1-b24e48937dc2"]}` |
| B07_tip_payout | PASS | `{"jwt_denies": true, "edge_denies": true, "grant_ok": true, "grants": {"batata_settle_live_tip_from_stripe": [{"anon_exec": false, "auth_exec": false}], "batata_wallet_payout_finis` |
| B08_resume_webhook | PASS | `{"cpi_resume_after_paid": {"http": 400, "body": {"error": "Checkout blocked: order status 'pago' cannot start payment."}}, "order_after_resume": {"status": "pago", "amount_paid_cen` |
| B09_notifications_wallet | PASS | `{"tables": {"user_notifications": true, "wallets": true, "wallet_transactions": true, "stripe_checkout_events": true, "live_tips": true}, "recent_notif_n": 20, "events_n": 4, "wall` |

## Escopo executado

1. **sk_test** — probe Edge efémero.
2. **Baseline 13,25€ Ana Marques** — classificada; **não apagada**.
3. **begin mão/mao** — RPC commerce begin.
4. **E2E carrier S2S** — CPI → (PI null) → Playwright Checkout TEST → session paid → order `pago` (1271 / shipping 299).
5. **Refund Edge** — idempotente.
6. **Bundle** — multi-linha.
7. **Tip/payout smoke** — deny JWT/Edge + grants.
8. **Retoma CPI / webhook idempotência** — CPI bloqueia após pago; replay assinado documentado.
9. **Notificações/wallet** — schema real.

## Follow-up B04b

- Causa original: `session_payment_intent_null` na CS `cs_test_a0TLKYD…` (ronda 1).
- Retry: nova CS `cs_test_a0qwMSXy…` + Playwright hosted TEST → order `pago` / PI `pi_3Ub0DrQnkWancGrp0VxNYDEf`.
- Provas: `B04b_carrier_pay.json`, `B04b_playwright_pay.json`, `B04b_sandbox_pay.json`, `B08_resume_webhook.json`, `B08_webhook_replay_proof.json`.

## Provas

Ficheiros em `PROVAS/*.json`.

## FAIL / avisos

Nenhum.

## PEDIDO_HUMANO

Nenhum — Checkout Stripe TEST pago via Playwright (`4242…`).

## Cleanup

Artefactos `TESTE-C3-243-B` limpos nas rondas de teste. Baseline Ana Marques **preservada**.
