# Comparação histórica — após freeze cego 243

Comparado **depois** de `RELATORIO_CEGO_ORIGINAL.md` / CP06.

| Fonte | Foco | Veredicto deles | Cruzamento com C10-243 UX |
|-------|------|-----------------|---------------------------|
| **239 C3** | Integral A–E · 2047/237 | NO-GO | Mão era FAIL P0 backend — **nesta ronda UX** mão+Stripe TEST **PASS** (71,53 € Pago) → alinhado com fix **242** |
| **240** | Cego RO + HTTP | NO-GO · P0 hand CHECK | Idem; C10 confirma jornadas pós-fix na app |
| **241 RT** | Bundle underpay · LIVE settle · expire | NO-GO | Fora do eixo UX device; **não retestado** aqui (código/PROD) |
| **242 C1** | Consolida 239–241 | NO-GO comercial · P0 técnicos CLOSED | Gate A5 «pedir João Stripe» — **exercido nesta missão** (PASS) |
| **218 C10** | UX 2042/217 | SEM GO · RLS orders | RLS/Stripe abertura: **PASS** em 2047; falha silenciosa **persiste** no retry stock (F001) |
| **234 C10 R3** | UX 2043/233 | SEM GO · Perfil sem Encomendas | **Corrigido** em 2047: Encomendas+Favoritos visíveis |

## Novidades desta ronda (não só eco)

- Notificação CTA → Home Diretos (F003) + copy concatenada (F004)
- Back GRAVADO → launcher (F002)
- Stock fantasma / copy Encomendas sem pendente (F001)
- Hub `version.json` 2045 vs stamp 2047; `hub.html` embed
- Tap Marketplace → GRAVADO (F006)
- Compra TEST independente Lagostina mão **além** da ref. 13,25 €
