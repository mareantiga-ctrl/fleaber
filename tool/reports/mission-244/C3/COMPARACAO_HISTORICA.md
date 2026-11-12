# COMPARAÇÃO HISTÓRICA — C3-243 vs 239 / 240 / 241 / 242

**Regra:** classificação só após freeze cego (`FASE2_FREEZE/`, `RELATORIO_CEGO_ORIGINAL.md`).  
**Fontes:** ZIP 239; `mission-242/240|241`; `_hist/242/entrega` (C1-242).  
**Princípio:** ausência de teste ≠ falha comprovada.

## Legenda

| Classe | Significado |
|--------|-------------|
| NOVO | Achado 243 sem espelho claro em 239–242 |
| REGRESSÃO | Estava PASS/FIXED e agora FAIL sob prova |
| CONHECIDO ABERTO | Já reportado e ainda FAIL/PARTIAL |
| CORRIGIDO | Antes FAIL/P0 e agora PASS sob prova 243 |

## Tabela

| Achado 243 | Classe | Base histórica | Prova 243 |
|------------|--------|----------------|-----------|
| Begin mão `dpd_service=null` | **CORRIGIDO** | 239 HAND-BEGIN FAIL; 240 F240-014; 242 P0-A PASS | hand_begin; B03; C3-begin-hand |
| `batata_verify_cron_jobs` ok | **CORRIGIDO** | 239 PARTIAL; 242 mig 93600 | E01; baseline |
| Bundle INSERT coerção catalog | **CORRIGIDO** (revalidado indireto) | 241 RT-P0-01; 242 P0-B | C8 fingerprint + C4 coerce_ok=true |
| Bundle confirm-quote **não persiste cents** / CPI 400 | **NOVO** (residual pós-242) | 242 não provou confirm-quote→pay E2E | C4 `04_bundle_conjunto.json` |
| Carrier Stripe E2E pago | **CORRIGIDO**/mantido PASS | 239 CARRIER PASS | B04 adenda pay_ok |
| Webhook replay idempotente | **CORRIGIDO**/PASS | 239 núcleo webhook | B08_webhook_replay_proof |
| `fleaber.pt/stripe-success` 404 | **CONHECIDO ABERTO** | 239 STRIPE-SUCCESS FAIL | B04/B08 hosted title 404 |
| GoTrue recover 500 vs 200 | **CONHECIDO ABERTO** | 239 F-085; 242 H-02 | A-20 |
| Lista Encomendas 13,25€ Android | **CORRIGIDO**/PASS (adenda) | 239 A5 incompleto | D `43-comprado` PASS |
| Gate A5 UI Stripe TEST full | **CONHECIDO ABERTO** | 239 A5 PARTIAL; 242 H-01 | D A5 PARTIAL; pedido João |
| E refund-order / begin rail | **CORRIGIDO** interpretação | — | E PASS (adenda deepen) |
| schema_migrations ausente | **CONHECIDO ABERTO** | 239 MIG-LEDGER; 240 F240-007 | E04 PASS COM AVISO |
| Notifs `order_paid_*` ausentes pós-pago 13,25€ | **NOVO** | não destacado como FAIL fechado em 239 matriz top | baseline_order_1325_notifs |
| Seek gravados | **CONHECIDO ABERTO** / NOT_TESTED profundo | 239 SEEK FAIL | D só tiles GRAVADO |
| `refund-order` health 404 | **NOVO/AMBIGUO** | — | E03 404 vs B05 PASS autenticado |
| Begin signature PostgREST 404 (E05) | **NOVO/AMBIGUO** | — | E05; outros begins PASS com args completos |
| RLS/IDOR/financial deny | mantém PASS | 239 SEC-P0 | SubA |
| APK 2047 / Hub 237 | mantém PASS | 239 baseline | D01/D02 |

## Leitura C1-242

Os quatro P0 declarados (mão, bundle INSERT, LIVE settle sticky, expire vs Session) **não foram desmentidos** pela auditoria cega 243 no que foi retestado (mão+cron+fingerprint bundle guard).  
**Contudo:** o caminho `product_bundles` **confirm-quote → persistência → CPI** falha sob prova (C4) — bloqueio comercial distinto do underpay INSERT.  
LIVE settle sticky e expire vs Session: **não re-atacados ofensivamente** nesta missão (fora do núcleo cego runtime); classificados como **não revalidados 243** (não CORRIGIDO por 243, não REGRESSÃO).

## Veredicto comparado

| Missão | Veredicto |
|--------|-----------|
| 239 C3 | NO-GO (mão P0) |
| 240 | NO-GO (mão P0 + financeiro legado) |
| 241 RT | NO-GO (bundle/LIVE settle/expire) |
| 242 C1 | NO-GO comercial; P0 técnicos PASS |
| **243 C3** | **NO-GO comercial**; P0 mão+cron CORRIGIDOS; lista 13,25€ Android PASS; **C4 conjuntos quote persistência FAIL**; A5 Stripe UI PARTIAL |
