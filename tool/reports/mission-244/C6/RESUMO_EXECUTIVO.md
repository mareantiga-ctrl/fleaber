# RESUMO EXECUTIVO — 243 C6 Red Team cego de segurança (pós-242)

**Baseline:** PROD + código após C1-242 (migs `93300`–`93600`), APK **2047**, Hub **237**.  
**Método:** fase cega → freeze → comparação 220/234/239–242. Probes não destrutivos; sem dinheiro real; Stripe LIVE/DPD OFF; sem alteração de código/PROD.

## Veredicto: **NO-GO**

## Porquê

1. **P0 novo confirmado em PROD (C243-F-019 / F-020):** comprador autentica e força portes **0 €** num checkout com método **Envio Transportadora (DPD)** injectando `p_delivery.shipping_modality=hand` (ou `dpd_service=hand`). O quote devolve 0; `checkout_begin` grava `shipping_cents=0` e a encomenda fica com modalidade DPD (`shop_to_shop`) e `shipping_cents_charged=0`. Qualquer PaymentIntent que cobre o total do attempt subcobra portes.
2. Residuais P2: GoTrue recover enum (F-006), `set_order_delivery_hand` (F-002), guest bearer revoke (F-024), seller PATCH delivery PII (F-026).
3. P3: spoof `chats.last_message` (F-027).

## O que melhorou desde 234-C6

| Antes (234/220) | Agora (243) |
|-----------------|-------------|
| Oracle anon reconcile (P1) | **PASS** 401 |
| Buyer Connect/payout (P2) | **PASS** seller_only |
| DPD get_label buyer | **PASS** 403 |
| Withdrawal vs trigger | **PASS** |
| auth-recover redirect evil | **PASS** allowlist |

## Relação com 240/242

242 fechou CHECK hand/`dpd_service` e bundle underpay; **não** fechou o early-return do quote quando `p_delivery` diz `hand` sob método carrier. Isto é um vetor plausível para o sintoma F240-002 (carrier portes 0).

## Entrega

ZIP exclusivo: `00-fleahub-zips/243-C6-redteam-cego-seguranca.zip`  
Sem fixes, deploys, migrações ou GO comercial.
