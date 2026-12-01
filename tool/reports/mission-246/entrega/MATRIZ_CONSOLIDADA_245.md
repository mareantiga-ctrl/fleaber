# Matriz consolidada — auditorias 245 → correções 246

Baseline: APK **2048** · Hub **244.2** · migs até `94410` · branch `c2/e83-checkout-visual`

| ID | Auditor | Sev | Estado 246 | Causa-raiz | Correção | Aceitação |
|----|---------|-----|------------|------------|----------|-----------|
| C8-N05 / D10-F004 | C8+D10 | P1 | CONFIRMADO→FIXED_CODE | held_qty conta active sem `released_at IS NULL` | `94600` | hold libertado não bloqueia stock; Hub sellable |
| C8-N01 | C8 | P0 | CONFIRMADO→FIXED_CODE | refund_id em status=pago | `94604` guard | update pago+refund → cancelado_reembolsado |
| C8-N02 | C8 | P1 | CONFIRMADO→PARTIAL | attempt timed_out vs order com PI | documentado; heal attempt mirror **STOP PROD** | — |
| C8-N03 | C8 | P1 | CONFIRMADO→PARTIAL | S2H pago sem morada | begin já selava snapshot; gate delivery pós-pago `94601` | não mutar morada pós-pago |
| C8-N04 | C8 | P1 | CONFIRMADO→DOC | amount_paid null legado | classificar «Pagamento na App» vs heal | **STOP** heal dados |
| C6-F-012 | C6 | P1 | CONFIRMADO→FIXED_CODE | no_reopen sem cancelado_reembolsado | `94601` | JWT não reabre |
| C6-F-013b | C6 | P1 | CONFIRMADO→FIXED_CODE | set_delivery_home em pago | `94601` already_paid | RPC returns already_paid |
| C10-F245-01 | C10 | P0 | CONFIRMADO→FIXED_CODE | begin→revalidate **sem** p_delivery; erros mascarados | `94602` + Flutter delivery fields | Pickup+PUDO begin OK |
| C10-F245-02 hub.html | C10 | P0 | DUPLICADO/STALE | 244.2 já publicou redirect | verificar HTTP 200 | — |
| C10-F245-03 Hub vazio | C10 | P0 | CONFIRMADO→FIXED_CODE | hub_sellable←held_qty zombi | `94600` | artigos list_on_marketplace reaparecem |
| C10-F245-04 Hub encomendas | C10 | P0 | CONFIRMADO→PARTIAL | fontes/views diferentes app vs Hub | documentado; sem mudança schema sem prova | reteste pós-94600 |
| C10-F245-05 #/marketplace | C10 | P1 | CONFIRMADO→FIXED_CODE | rota inexistente | redirect Hub routes | `#/marketplace` → tab |
| C10-F245-06 stripe-success.html | C10 | P1 | NÃO_PRODUTO | path físico sob /fleahub/ não canónico | `/stripe-success/` 200 (244.2) | documentar |
| C10-F245-07 abandono Stripe | C10 | P1 | CONHECIDA | hold TTL | held_qty fix reduz fantasma | — |
| C10-F245-09 notifs dup | C10 | P1 | PARTIAL | inbox/FCM | sem causa única nesta ronda | reteste |
| C10-F245-10 Vendas scroll | C10 | P1 | FIXED_CODE | padding insuficiente TCL | perfil_widget padding | scroll alcança Vendas |
| D10-F001 storage | D10 | P1 | CONFIRMADO→FIXED_CODE | allowlist staging | `94603` | URL PROD aceite |
| D10-F002 paths /fleahub/hub.html | D10 | P2 | NÃO_PRODUTO | paths físicos errados | raiz canónica | docs |
| D10-F003 staging no bundle | D10 | P2 | CONFIRMADO | tree-shake/fallback | build note; rebuild Hub no GO publish | — |
| D10-F005 DPD flags | D10 | P2 | CONFIRMADO | BD vs Edge env | docs ops | GO ops |
| D10-F006 ops_env | D10 | P2 | CONFIRMADO | sessão órfã | docs; TTL futuro | — |
| D10-F007 tombstones expire | D10 | P2 | CONFIRMADO | GC retém linhas | docs métricas | — |
| C6 P2 ctt/GoTrue/guest | C6 | P2 | ANALISADO | vários | allowlist já rejeita ctt em parte; GoTrue SMTP BLOCKED_HUMAN | — |

## Dedupe holds
C8-N05 ≡ D10-F004 — uma correção `94600`.
