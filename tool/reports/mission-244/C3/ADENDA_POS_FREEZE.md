# ADENDA PÓS-FREEZE — C3-243

**Não altera** `RELATORIO_CEGO_ORIGINAL.md` nem `FASE2_FREEZE/`.  
Consolida fechos dos subagentes A–E e provas Android posteriores ao congelamento cego.

## Mudanças vs cego congelado

| Item | No cego | Após adenda | Prova |
|------|---------|-------------|-------|
| D05 Encomendas 13,25€ | FAIL/NOT_TESTED lista | **PASS** Android Comprado | D `43-comprado.*`, `43-encomendas-1325.json` |
| E03 refund-order health | FAIL 404 | **PASS** (404 app «Encomenda não encontrada», ≠ platform) | E `05_edge_health.json`, `11_deepen_*` |
| E05 begin pós-revoke | FAIL signature | **PASS** com `p_payment_rail=stripe` | E `12_begin_with_payment_rail.json` |
| B04/B08 | FAIL no freeze | **PASS** Playwright + webhook replay | B `B04_*`, `B08_*` |
| Pedido João 13,25 lista | aberto | **fechado** (só A5 Stripe UI resta) | `PEDIDO_HUMANO_JOAO.md` |

## Inalterado (mantém NO-GO)

- **C4** conjuntos confirm-quote → cents NULL → CPI 400 (**P0**)
- A5 Stripe TEST na app **PARTIAL**
- Notifs `order_paid_*` baseline (coord) / stripe-success 404 / GoTrue recover P2
