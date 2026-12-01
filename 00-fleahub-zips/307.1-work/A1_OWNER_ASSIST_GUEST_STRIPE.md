# Owner assist — fresh guest Stripe TEST (A1 307.1)

**Status:** LIVE link staged 2026-12-01 ~19:22 UTC · READY_OWNER_PAY  
**NO-GO / Stripe TEST / card 4242.**

## Link fresco (usar este)

- **Amount:** **3.28 EUR**
- **Order:** `65a3bde8-222c-4440-b845-6dedffed9686`
- **CS:** `cs_test_a0vY95b72xZvSV5jq9iyrUuL520GVIkMdk4Z5mDrGYoT0n6bGg0xNjpcJS`
- **URL:** ver `provas/A1_GUEST_OWNER_PAY.md` / `provas/A1_GUEST_CHECKOUT_STAGE.json` (`checkout_url`)
- **Instrução PT:** Abre o link em Chrome anónimo, cartão TEST 4242…, e carrega em **Pagar**.

## Pré
- Chrome janela anónima (sem login Fleaber).
- Cartão TEST `4242 4242 4242 4242` · data futura · CVC qualquer.

## Passos
1. Abrir o checkout URL acima (Hosted Checkout TEST já criado).
2. Pagar com cartão TEST (botão **Pagar** / Pay — só o dono).
3. Confirmar regresso à app/Hub (esperado: Mensagens / encomenda, não Home vazia).
4. Diz ao agente: `GUEST-PAY: PASS` + valor + se viu encomenda `pago`.

## O que A1 valida depois (sem passwords)
- `orders.status=pago` · `amount_paid_cents=328` · stock · sem 2.º crédito no replay settle.
- Script: `a1-monitor-guest-pay.py`
