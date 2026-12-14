# DECISIONS_MASTER L1–L10 — bullets curtos (PT) para Owner/Master

**Europe/Lisbon:** 2026-12-14 · Stripe TEST · DPD OFF · NO-GO · sem faturas reais  
**Código já preparado (simulação); respostas necessárias antes de PASS FIRME / lançamento.**

---

- **L1 — Quem emite a fatura de venda?** A) empresa Moloni do vendedor · B) plataforma (Mare Antiga) · C) misto conforme Particular/Profissional?
- **L2 — Consumidor final (sem NIF):** sempre OK em Particular C2C? Em Profissional B2C o NIF é recomendado ou obrigatório acima de X €?
- **L3 — DAC7:** a Fleaber reporta desde o dia 1? Quais limiares (€ / nº transacções)? Particular tem de aceitar aviso DAC7 antes da 1.ª venda?
- **L4 — Particular vs Profissional:** basta auto-declaração, ou Pro exige sempre KYC/docs? Mantemos distintivo só após verificação (119.7)? Particular sem badge OK?
- **L5 — Vendedores já activos:** aceitam o backfill C1 (Particular / Pro se já trader) ou obrigamos novo ack no próximo login?
- **L6 — Taxa Protecção Fleaber na faturação:** confirma documento próprio da plataforma (fora da fatura do vendedor) antes de qualquer emissão real?
- **L7 — Regime de IVA:** fica `pending_accountant` até GO do contabilista (sem margem/normal IVA escolhido pelo C1)?
- **L8 — NIF estrangeiro:** por agora só validador PT (9 dígitos); estrangeiro = texto livre + país — OK?
- **L9 — Conservação RGPD/fiscal do NIF do comprador:** qual prazo e texto para a política de privacidade?
- **L10 — Preços/comissões por tipo de vendedor:** mudar comissão / Seguro / payout Particular vs Pro, ou manter igual até decisão comercial?
