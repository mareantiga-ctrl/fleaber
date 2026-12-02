# stripe-webhook

When Stripe confirms payment, this edge settles the same way as the return URL
(`create-payment-intent` / `create-live-tip-checkout`). The app redirect stays;
the webhook is the safety net.

## Authorized project (Mission 310.1)

**SUPABASE PROD ONLY** `bpmpkzwnrbmuqnhgdscf` for ops / delivery.

```powershell
powershell -File tool/deploy_edge_functions_safe.ps1 `
  -ProjectRef bpmpkzwnrbmuqnhgdscf `
  -Functions stripe-webhook
```

- URL: `https://bpmpkzwnrbmuqnhgdscf.supabase.co/functions/v1/stripe-webhook`
- Stripe **TEST** mode keys/secrets may be configured **against this PROD Supabase
  webhook** until commercial GO (NO-GO: no LIVE money moves).
- **Stripe TEST ≠ Supabase TEST.** Never deploy this function to
  `fxdknzrqjenzqcvnwqqq` and never paste TEST-project deploy recipes here.
- Drift guard: `tool/reports/mission-308.2/A1/tests/webhook_drift_guard.ps1`
  (repo must match PROD before deploy).

## Events (minimum)

- `checkout.session.completed`
- `checkout.session.async_payment_succeeded`
- `payment_intent.succeeded`
- `charge.refunded`
- dispute / refund families as configured in PROD

## Anti-regression

- Normal purchase + return URL still works
- Stock trigger only on transition to `pago`
- Payment chat messages stay de-duplicated when possible
