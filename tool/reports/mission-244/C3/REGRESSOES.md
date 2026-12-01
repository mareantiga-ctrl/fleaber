# REGRESSÕES — C3-243

## Regressões P0 comprovadas

**Nenhuma** face aos P0 239/240/241 que 242 declarou FIXED e que 243 retestou:

- Begin mão: **não** regride (PASS).
- Cron verify: **não** regride (PASS).
- Carrier Stripe E2E: **não** regride (PASS adenda).

## Residuais / possíveis regressões de caminho

| Item | Nota |
|------|------|
| C4 bundle confirm-quote persistência | Não é regressão do INSERT coerce (ainda OK); é **falha de caminho de pagamento de conjuntos** não coberta pelo reteste 242 E2E. Tratar como **NOVO residual**, não como undo do P0-B. |
| E05 begin signature 404 | Ambiguidade de assinatura PostgREST; begins noutros scripts PASS — **não** classificar como regressão de begin mão. |

## Melhorias vs 239

- HAND-BEGIN FAIL → PASS  
- VERIFY-CRON PARTIAL → PASS  
- Baseline compra mão 13,25€ real em PROD+Stripe TEST+UI chat
