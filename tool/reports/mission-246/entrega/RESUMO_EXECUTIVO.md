# Resumo executivo — Missão 246

## Objectivo
Correção consolidada das falhas C6/C8/C10/D10 (ZIP 245), causas-raiz partilhadas, **STOP antes de PROD**.

## Causas-raiz partilhadas eliminadas (código preparado)
1. **Stock fantasma / Hub vazio:** `batata_product_held_qty` ignorava `released_at` → holds zombi → `hub_sellable=false`.
2. **Pickup `invalid_shipping_method`:** `begin` não encaminhava `p_delivery` ao `revalidate`; erros de quote mascarados.
3. **Reabertura financeira:** `cancelado_reembolsado` fora do guard no_reopen; delivery home em encomenda paga.
4. **Storage PROD:** allowlist só staging.

## Artefactos
- Migrations `94600`–`94604` (não aplicadas PROD).
- Flutter: delivery PUDO no begin, humanize erros, rota `#/marketplace`, padding Perfil.
- Matriz consolidada + plano APPLY/ROLLBACK.

## STOP
Sem apply PROD, sem FTP Hub, sem install APK, sem heal financeiro automático.
Aguarda autorização para aplicação controlada.
