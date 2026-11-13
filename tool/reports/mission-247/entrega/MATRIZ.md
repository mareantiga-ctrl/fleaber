# Matriz única — Missão 247

Formato: ACHADO → CAUSA-RAIZ → CORREÇÃO → TESTE → RESULTADO → ESTADO

| ACHADO | CAUSA-RAIZ | CORREÇÃO | TESTE | RESULTADO | ESTADO |
|--------|------------|----------|-------|-----------|--------|
| C8-N01 pago+stripe_refund_id | refund-order grava refund_id antes de finalize | 94604 guard + heal dry-run SQL | A1 RO DB; Stripe object RO | DB confirma; Stripe sk_test ausente | BLOCKED_EXTERNAL_EVIDENCE (heal) / FIXED_CODE 94604 pending FIXED_TESTED isolado |
| C8-N02 attempt timed_out vs order PI | expire sem espelhar IDs Stripe | 94702 mirror RPC dry_run | A1 RO | DB confirma mismatch | BLOCKED_EXTERNAL_EVIDENCE (Stripe) / OPEN heal |
| C8-N03 S2H pago sem morada | checkout sem snapshot / legado | 94601 gate pós-pago; **não** inventar morada | A1 RO | 1–2 rows sem line1 | BLOCKED_HUMAN_ACTION |
| C8-N04 amount_paid null | 4 method null + 1 «Pagamento na App» (com attempt) | 94703 guard futuros + heal dry-run | A1 RO classify | classificado | FIXED_CODE (94703); heal legado OPEN / BLOCKED_EXTERNAL se Stripe |
| C8-N05 / D10 held_qty zombi | held_qty ignora released_at | 94600 | PROD RO: held def **ainda sem** released_at | 94600 não aplicada PROD | FIXED_CODE → aguarda APPLY (OPEN até PROD+teste) |
| C10-F245-01 Pickup invalid_shipping | begin sem p_delivery | 94602 + Flutter PUDO | estático 246 | FIXED_CODE | OPEN até FIXED_TESTED pós-APPLY |
| C10-F245-03 Hub marketplace vazio | held_qty fantasma | 94600 | RO held_qty | depende de APPLY | OPEN até APPLY |
| C10-F245-04 Hub encomendas ≠ Android | tab Vendido por defeito (F245-13) + mesma query buyer_id | default tab Comprado + preferência buyer/seller | A3 RO + Flutter | mesma BD; UX corrigida | FIXED_TESTED (tab UX unitário/código) — reteste device OPEN |
| C10-F245-05 #/marketplace 404 | rota ausente | hub_routes 246 | estático | FIXED_CODE | OPEN reteste Hub publish |
| C10-F245-06 stripe-success 404 | path FTP | 244.2 publish | 244.2 | FIXED_TESTED publish anterior | NOT_REPRODUCED_WITH_EVIDENCE se 244.2 OK |
| C10-F245-09 notifs duplicadas | 14d: 46 buyer notifs / 46 dedupe distintos; 0 dup dedupe | 94701 reforço + evidência RO | `provas/a1/05_ops_edge_n04_notifs.json` | sem colisão dedupe | NOT_REPRODUCED_WITH_EVIDENCE (UI 2×vendedor = 2 encomendas distintas) |
| C10-F245-10 Vendas sob nav | padding insuficiente | 246 padding 168 | estático | FIXED_CODE | OPEN reteste TCL |
| C10-F245-13 tab Vendido default | initialIndex 0 | initialIndex 1 + preferência | código | FIXED_TESTED (código) | FIXED_TESTED |
| A2 Saco cancel/empty/dismiss | UI incompleta Hub vs Android | 94700 RPCs + Hub/Android UI | flutter test live_bag_cancel_dismiss | 6/6 PASS | FIXED_TESTED (UI invariants); RPC PG OPEN isolado |
| A4 94600–94604 PG isolado | Docker/staging indisponível | scripts sql_regression_247 | docker down / staging CredMan MISS | não executado | BLOCKED_EXTERNAL_EVIDENCE |
| Staging ref Hub SEO | allowlist host index | intencional hub_seo | grep | justificado | NOT_REPRODUCED_WITH_EVIDENCE (não é bug) |
| DPD flags vs Edge | config ops | — | — | — | BLOCKED_HUMAN_ACTION |
| ops_env órfã | sessão `9afdbd29…` stripe_mode=test `closed_at=null` desde 2026-11-06 | fechar sessão (humano) | `provas/a5/ops_flags_ro.json` | 1 órfã confirmada RO | BLOCKED_HUMAN_ACTION |
| DPD flags vs Edge | create/return/tracking OFF; rates/home ON com notas «até GO» | alinhar notas/flags | A5 RO | documentado | BLOCKED_HUMAN_ACTION (revisão Rui/GO) |
| GoTrue SMTP / guest recover | dashboard Auth | — | — | — | BLOCKED_HUMAN_ACTION |
| sk_test CredMan | só Live no CredMan | — | probe CredMan | MISS | BLOCKED_EXTERNAL_EVIDENCE |
| APK install / Hub FTP / PROD mig | STOP missão | — | — | — | BLOCKED_HUMAN_ACTION (aguarda GO) |

## Separação

### 1. Código corrigido e testado (nesta máquina)
- Saco Hub+Android: cancelar / esvaziar / remover terminal
- Encomendas default Comprado
- Notif trigger dedupe (migration preparada)
- Flutter unit tests bag 6/6 PASS
- Heal/mirror scripts dry-run preparados

### 2. Dados históricos (reparação — STOP sem GO)
- N01/N02/N04 heals (`a1_heal_scripts_dryrun.sql`)
- N03 ops humano (morada ou reembolso)

### 3. Config externa
- CredMan `FleaberStripeSecretTest`
- ops_env / DPD / GoTrue SMTP
- Docker ou Staging Postgres para FIXED_TESTED das migs

### 4. Ainda OPEN / bloqueados
- APPLY PROD 94600–94702
- Stripe RO object confirmation
- Reteste device TCL + browser pós-APPLY
- Marketplace Hub vazio até 94600 em PROD
