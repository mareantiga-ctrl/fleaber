# Missão 247 — Resumo executivo

**STOP PROD.** Integra 246 (`764a1fd`) + fecha pendências possíveis sem mutar PROD.

## Feito
1. **A1** — Verdade financeira RO (PROD): N01–N04 confirmados na BD. Stripe object RO **bloqueado** (sem `sk_test` no CredMan; só Live). Scripts heal/mirror dry-run preparados.
2. **A2** — Saco Hub+Android: Cancelar reserva (todas activas não pagas), confirmação, Esvaziar saco, Remover do saco (expiradas/terminadas sem 2.ª libertação de stock), mensagens paid→Encomendas. RPCs `94700`.
3. **A3** — Encomendas: default tab Comprado (causa provável F245-04). Notifs: dedupe INSERT+UPDATE `94701`. Marketplace vazio depende de `94600` APPLY.
4. **A4** — Migrations 94600–94702 preparadas; regressão SQL escrita; **Docker/staging indisponível** → PG isolado BLOCKED.
5. **A5** — Staging SEO ref justificada; DPD/ops_env/GoTrue = BLOCKED_HUMAN_ACTION.

## Não feito (limites)
- APPLY SQL/Edge PROD, heal dinheiro, FTP Hub, APK, Stripe LIVE, reembolsos reais.
- Confirmação objectos Stripe (falta `FleaberStripeSecretTest` ou GO probe).

## Próximo GO necessário
1. Credencial sk_test OU autorização probe Edge RO.
2. APPLY migs 94600→94702 + smoke isolado/staging.
3. Heal N01/N02/N04 linha-a-linha com evidência Stripe.
4. Publish Hub + APK 2049.
