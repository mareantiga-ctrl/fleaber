# Subagente B — Checkout, Stripe, estados, idempotência

## Método
`prod_probe_B_checkout.py` + grants seal/expire.

## Resultados
- Status attempts: maioria `timed_out` (51); `payment_processing` activos = 3 (não expirados).
- Zombies `payment_processing` + expired + sem PI = **0**.
- Expire `batata_expire_stale_commerce_checkouts`: service_only; menciona `cs_`.
- Seal shipping: grants só postgres/service_role.
- Dup CS/PI em orders: padrão bag (n=2) — esperado.
- Tip/payout verified path: ver D.

## Achados próprios
Nenhum P1 novo. Estado financeiro incompleto histórico melhorado vs memória operacional anterior.
