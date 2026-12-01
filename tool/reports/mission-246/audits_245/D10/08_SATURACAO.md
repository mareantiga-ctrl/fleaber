# Justificação de saturação

Saturação **não** significa cobertura total.

## Critérios atingidos

1. Superfícies críticas mapeadas: authz SQL, money guards, stock/holds, Hub público, Edge anon, DPD/Stripe sticky, disputes/storage, cron/expire.  
2. Hipóteses de maior risco (escalada dinheiro JWT, stream keys, Edge abertas, oversell/holds, allowlists) verificadas ou rejeitadas com prova.  
3. Rondas 12–15 aprofundaram a **mesma classe** (holds zombi) sem abrir nova classe P0.  
4. Pistas restantes são E2E device / LIVE money — **bloqueadas** por regras da missão, não por falta de curiosidade.  
5. Comparação histórica feita só no fim.

## O que ficaria para uma ronda extra (fora de saturação útil agora)

- Reproduzir writer exacto do zombi hold em staging isolado.  
- E2E dispute upload PROD após fix F001.  
- Device APK 2048 smoke.  
- Confirmar valor efectivo `DPD_SHIPPING_RATES_LIVE` no runtime Edge (sem expor secrets).
