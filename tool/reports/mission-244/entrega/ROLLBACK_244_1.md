# Rollback 244.1

## App / APK
1. Reinstalar APK anterior (`versionCode` 2047) com `adb install -r` do ZIP 238/2047.
2. Ou `git revert` do commit `c1/244.1-fecho-pendentes` e rebuild.

## SQL PROD
- `94400`–`94404` e `94410`: **não** drop automático. Rollback = migration inversa só com autorização explícita (estados financeiros).
- Em dúvida: manter `cancelado_reembolsado`; não reverter para `cancelado`+paid.

## Edge
- Redeploy snapshot pré-244 de `reconcile-stale-checkouts` a partir do ZIP 242 se necessário.

## Hub
- Nada publicado nesta missão — rollback Hub = N/A.
- Ficheiros locais em `deploy/fleaber_pt/` e `website/hub.html` revertem com o git revert do commit 244.1.

## Stripe / DPD
- Sem alterações comerciais nesta missão.
