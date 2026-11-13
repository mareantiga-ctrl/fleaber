# Não testado / limites — Missão 245

- Stripe LIVE e webhooks LIVE (proibido)
- Criação de expedição DPD QA/comercial end-to-end (proibido comercial; S2S/S2H só RO)
- Entrega em mão física E2E device
- Concorrência real dois buyers no mesmo SKU (só análise código + holds)
- Bundle pay E2E pós-94401 (só censo RO bundles)
- MB WAY rail completo
- Levantamento Stripe Connect payout real
- Crash inject `after_stripe_before_db` em refund-order (existente no código; não executado)
- Hub UI vs order status para N01 (Android/Hub screens)
- OCR/notificações push conteúdo exacto pós-refund
- Reprodução controlada em staging isolado (só PROD RO + RPC quote)
- 242 P0 A/B/C reteste profundo (fora de âmbito «não mecânico 243»; spot: hand_dpd=0)
