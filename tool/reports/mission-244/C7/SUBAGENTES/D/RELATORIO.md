# Subagente D — Refunds, chargebacks, carteira, tips, payouts

## Método
`prod_probe_D_wallet.py`, tip settle JWT, tip edge static, has_verified_op.

## Resultados
- `batata_settle_live_tip_from_stripe`: JWT → `forbidden_tip_settle`; grants svc; verified_op.
- Payout finish / record_verified / apply_tip_once: sem EXECUTE anon/auth.
- Tip pending create: só postgres/service_role.
- Partial refund: percent do seller offer; Stripe obrigatório pós-envio.
- Tip edge: `resolveStripeSecretForMode("test")` default; regista `p_stripe_livemode`.
- Obligations: terceiros `blocked:null` (sem oráculo saldo).

## Achados próprios
Nenhum P0/P1 novo. OK-TIP na matriz.
