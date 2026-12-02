# C3-243 · SUBAGENTE C — Marketplace / Stock / Entregas

**Modo:** auditoria cega (código + PROD `bpmpkzwnrbmuqnhgdscf` + harness `tool/run_zip144_2_stripe_e2e_prod.py`). Sem leitura de 239–242.  
**Tag:** `TESTE-C3-243-C` · cleanup OK (`PROVAS/99_cleanup.json`).  
**Data run:** 2026-11-12T15:46Z · script `SCRIPTS/c3_243_c_marketplace_audit.py`

## Veredicto do subagente

**NO-GO parcial no eixo conjuntos:** um **P0** bloqueia o fluxo conjunto→pay (`confirm_quote` não persiste cents).  
Restantes eixos pedidos (helpers, quotes, begin mão/carrier, stock/expire/race, zombies RO, DPD quote-only, evidência runtime 93300–93600) **PASS** com prova PROD.

| Contagem | Valor |
|---|---|
| PASS | 13 (incl. AUTH) |
| FAIL | 1 (`C4-conjunto-ate-pay`) |
| PASS_COM_AVISO | 0 |

## Matriz (resumo)

| ID | Status | Prova |
|---|---|---|
| C1 helpers hand≠pickup≠sealed | **PASS** | `PROVAS/01_helpers_hand_pickup_sealed.json` — 12 casos; `hand`/`mao`/`entrega em mão` só hand; `pickup`/`levantamento`/`dpd_pickup`/`shop_to_shop` só pickup; `carrier`/`shop_to_home` sealed sem hand/pickup; zero overlap |
| C2 quote hand=0 | **PASS** | `02_quotes.json` → 0¢ |
| C2 pickup fail-closed | **PASS** | `pickup`/`levantamento` sem PUDO → `pickup_point_required` |
| C2 S2S+PUDO | **PASS** | 299¢ |
| C2 spoof peso | **PASS** | linhas vazias + peso delivery → fail-closed; com linhas catálogo = 449¢ (ignora spoof) |
| C3 begin mão | **PASS** | `03_begin_hand.json` — `shipping_modality=hand`, **`dpd_service=null`**, portes 0; setter `batata_set_order_delivery_hand` idem |
| C3 begin carrier S2S | **PASS** | `03_begin_carrier_s2s.json` — `dpd_service=shop_to_shop`, 299¢, PUDO selado |
| C3 begin pickup sem PUDO | **PASS** | `03_begin_pickup_no_pudo.json` — rejeitado |
| C4 conjuntos até pay | **FAIL** | `04_bundle_conjunto.json` + `04b_finding_bundle_cents_wipe.json` |
| C5 holds / expire / race qty=1 | **PASS** | `05_stock_holds_expire_race.json` — hold→available=0; 2º begin `all_unavailable`; expire→timed_out + stock livre |
| C6 zombies `payment_processing` RO | **PASS** | `06_payment_processing_zombies_ro.json` — 0 stale com hold activo (amostra 40) |
| C7 DPD QA quote only | **PASS** | `07_dpd_qa_quote_only.json` — S2S €2.99 / S2H €4.49; `dpd-pudo-list` 200; **sem** `dpd-expedition` / `dpd-qa-rui-create` |
| C8 mig 93300–93600 runtime | **PASS** | `08_mig_93300_93600_runtime.json` — objectos/comportamento; `schema_migrations` null/ausente |

## Achado P0 — C3-243-C-F001

**`batata_bundle_seller_confirm_quote` devolve cents no JSON mas a BD fica `articles_cents`/`shipping_cents`/`grand_total_cents` NULL.**

- INSERT coerce catálogo (hostile `total_eur=1` → `9.00`) **OK** (93400).
- RPC seller confirm: HTTP 200 `ok:true`, `articles_cents=900`, `shipping_cents=299`, `status=awaiting_payment`.
- SELECT imediato na mesma linha: status `awaiting_payment` mas **cents todos NULL**, `quote_fingerprint` NULL.
- Definição PROD da função: **não** faz `set_config('batata.commerce_confirm'…)` nem `allow_internal_order_cols`.
- `batata_product_bundles_guard_write` em UPDATE, com `auth.role=authenticated` e sem GUC internal, reescreve `NEW.articles_cents := OLD.articles_cents` (null).

**Impacto:** selo monetário do conjunto não existe na BD → caminho até pay (validate/payBundleNow/CPI com quote selada) **não é fiável**. Não se inventou PASS de pay.

Nota de contrato: o RPC PROD **não aceita modalidade `hand`** (remap para `shop_to_shop` + exige peso). Teste C4 usou S2S+PUDO+peso — o wipe ocorre na mesma.

## Código alinhado (sem prova runtime extra)

- `lib/utils/fee_calculator.dart`: pickup/levantamento → `FormatException` (não €0); hand exact → 0.
- CHECK PROD `orders_dpd_service_chk`: `NULL | shop_to_shop | shop_to_home` — coerente com begin mão (`dpd_service` NULL).

## Cleanup

Tag `TESTE-C3-243-C`: produtos deslistados, orders canceladas, attempts timed_out, holds released, bundles cancelled. Ver `PROVAS/99_cleanup.json`.

## Limitações honestas

- `supabase_migrations.schema_migrations` não listou versões `20261112093*` (null/erro) — evidência 933–936 por **objectos/comportamento**, não por versão tabular.
- Corrida qty=1: best-effort sequencial (não dois clients paralelos no mesmo ms); 2º begin bloqueou via stock.
- Pay conjunto: não forçado via Stripe TEST após P0 de persistência; CPI só com `bundle_id` confirma `Missing payment metadata` (exige `order_id`+`buyer_id` como o app).
- Sem DPD create comercial (cumprido).
