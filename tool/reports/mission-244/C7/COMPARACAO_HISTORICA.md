# COMPARAÇÃO HISTÓRICA — pós-congelamento cego

**Ordem:** este ficheiro foi escrito **depois** de `RELATORIO_CEGO_ORIGINAL.md` (CP02).

## Fontes comparadas

- C7 próprio: ZIP **234** (R3) matriz F-043…047  
- Baseline correcção: ZIP **242** RESUMO (consolida 239/240/241)  
- README linhas 239–241 (só títulos P0, sem reabrir pacotes cegos alheios em profundidade)

## Mapa 234 → estado pós-242 / 243 cego

| ID 234 | Tema | Pós-242 / probe 243 | Nota |
|--------|------|---------------------|------|
| F-043 pickup €0 | underpay | **MITIGADO** → raise `pickup_point_required` | €0 silencioso fechado; **mas** F-243-01: PUDO legítimo ainda quebrado |
| F-044 peso×pickup €0 | combo | **MITIGADO** | pickup já não devolve 0; weightless+pickup → raise |
| F-045 zombies processing | estados | **MITIGADO** | count expired processing no_pi = 0; muitos `timed_out` |
| F-046 seal auth | ACL | **MITIGADO** | seal grants só service_role |
| F-034 funds_hold | money-guard | **MITIGADO** | `funds_hold_until` no guard |
| F-038 tip pending grants | tip | **MITIGADO** | create pending service_only |
| F-039 guest anon | guest | **AINDA ABERTO** = F-243-03 | residual |

## 239–241 (títulos) vs 243

| Tema auditado por outros | 242 afirma | 243 cego |
|--------------------------|------------|----------|
| Bundle `total_eur` underpay | corrigido (coerce+fail-closed) | **PASS** confirm `bundle_total_below_catalog` |
| Hand CHECK / dpd_service | corrigido | CHECK S2S/S2H; hand helpers OK |
| Settle LIVE sticky | tip edge default TEST | Static: `resolveStripeSecretForMode("test")` + livemode no record |
| Expire + `cs_` evidence | mig 93500 | Expire menciona `cs_`; zombies limpos |
| Carrier portes 0 | — | Carrier cotado ≠0; pickup fail-closed |

## Novidade 243 (não vista como tal em 234)

**F-243-01** é o efeito colateral do fecho F-043: ao impedir pickup€0 via `shipping_cents` raise, **não** se ligou `is_pickup` → ramo DPD+ref na quote. 234 reportou underpay; 243 reporta **disponibilidade PUDO**.

**F-243-02** (default S2H) não estava na matriz 234 como achado autónomo (havia S2H≠S2S como OK).
