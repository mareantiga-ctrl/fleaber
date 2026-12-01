# Subagente B — Stripe / webhooks / pagamentos (CEGO)

## Fluxos

1. begin → attempt+orders+holds  
2. CPI cria Checkout Session / PI → escreve IDs (order; mirror attempt em código recente)  
3. `stripe-webhook` settle + idempotência por event id  
4. Expire: sem IDs → timed_out; com IDs → queue → Edge reconcile → verified_ops → finalize

## Race windows

| Hipótese | Análise código/PROD |
|----------|---------------------|
| Pagamento após libertação stock | Hold released em expire; se webhook settle atrasado com attempt já timed_out — complete off-platform bloqueia; CPI settle deve ser auditado para revive |
| Sessão Stripe activa durante expire | Queue path quando cs_/pi_ presentes; Edge classify defer/expire |
| Webhooks duplicados/fora de ordem | `stripe-webhook` tem ramos idempotent settled; verified_ops |
| Falha parcial BD/Stripe/Edge | **PI na order, null no attempt** (amostra 9c08edb4) + refund |

## Evidência PROD

- Order cancelado paid=1061 pi=pi_3UaxWd… refund=re_… attempt timed_out pi=null stock=null hold released 13:30.  
- Provas: `PROVAS/RO21_*` … `RO27_*`.

## P0–P3 (B)

- **P1** Divergência order↔attempt Stripe IDs + terminal cancelado com dinheiro.  
- **P1** Stock não aplicado em caminho com amount_paid.  
- **P2** bodyExtras CPI desactivado quando selo existe (positivo).  
- **P2** Dual path settle CPI vs webhook.
