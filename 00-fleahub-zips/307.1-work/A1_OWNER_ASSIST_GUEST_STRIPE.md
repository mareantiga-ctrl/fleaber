# Owner assist — fresh guest Stripe TEST (A1 307.1)

**When:** only if Commander asks for fresh guest E2E tonight.  
**NO-GO / Stripe TEST / card 4242.**

## Pré
- Chrome janela anónima (sem login Fleaber).
- Hub `fleaber.pt` / fleahub marketplace.
- Anon ficha deve abrir (GRANT já verificado em BD).

## Passos
1. Abrir um artigo marketplace com stock (não o legado QA órfão).
2. Comprar / checkout convidado → Stripe Hosted Checkout.
3. Pagar com cartão TEST `4242…` (botão Pay no Stripe — só o dono).
4. Confirmar regresso à app/Hub (esperado: Mensagens / encomenda, não Home vazia).
5. Diz ao agente: `GUEST-PAY: PASS` + valor + se viu encomenda `pago`.

## O que A1 valida depois (sem passwords)
- `orders.status=pago` · `amount_paid_cents` · stock · sem 2.º crédito no replay settle.
