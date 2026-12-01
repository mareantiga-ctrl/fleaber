# Subagente / probes — Stripe · Auth · Edge (cego)

Execução local (wave-1 subagentes limitados → scripts).

| ID | Resultado |
|----|-----------|
| reconcile anon RPC | PASS 401 |
| reconcile Edge anon | PASS 401 |
| stripe-webhook no sig | PASS |
| Connect/payout buyer | PASS seller_only |
| refund foreign | PASS |
| tip ended live | PASS |
| auth-recover redirect | PASS allowlist |
| GoTrue recover enum | FAIL F-006 |

Sem charge Stripe; sem payout LIVE.
