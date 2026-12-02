# Bloqueios — Missão 243

| ID | Tipo | Detalhe | Impacto no veredicto |
|----|------|---------|----------------------|
| B-01 | Dinheiro real | Sem PaymentIntent pago / refund LIVE / payout LIVE | CPI charge path do P0 F-020 inferido por attempt.total; não cobrado |
| B-02 | DPD comercial | OFF | Não criar expedição real |
| B-03 | Stock QA | F-021/F-022 begin indisponível | Multi-line stamp e hold qty = PARTIAL/NOT_TESTED |
| B-04 | Subagentes wave-1 | Limite de modelos | Compensado por scripts locais + wave-2 |
| B-05 | GoTrue SMTP | recover exists→500 | Enum confirmado; causa SMTP não depurada (fora de scope destrutivo) |
| B-06 | Mailbox | redirect_to evil | Validado por código allowlist, não por email recebido |
