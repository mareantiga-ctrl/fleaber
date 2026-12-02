# RELATÓRIO CEGO ORIGINAL — C7 Missão 243

**Auditor:** C7 · Red Team financeiro/comercial cego  
**Baseline:** estado PROD pós-ZIP 242 (presença + código/migrações em disco; **sem** leitura dos resultados 239–241)  
**Ambiente:** `bpmpkzwnrbmuqnhgdscf` · CredMan RO/probe · ROLLBACK only · Stripe LIVE/DPD comercial = OFF  
**Data:** 2026-11-12  

Este documento foi **congelado antes** de `COMPARACAO_HISTORICA`.

---

## Âmbito cego

Subagentes:
- **A** Preços, descontos, conjuntos, proteção  
- **B** Checkout, Stripe, estados, idempotência  
- **C** Portes, DPD, mão, Pickup  
- **D** Refunds, chargebacks, carteira, tips, payouts  
- **E** Reservas, concorrência, expiração, stock  

## Síntese executiva (cego)

A baseline pós-242 apresenta **defesas sólidas** em tip settle, fee, bundle underpay, seal/tip-pending grants, e anti–portes-zero em pickup via fail-closed.  

Descoberta principal **nova** neste cego: **fractura de contrato Pickup** — o método `pickup`/`levantamento` **nunca entra** no ramo DPD da `batata_commerce_quote_shipping_cents` (não casa `%dpd%|%carrier%|%envio%|%transportadora%`), pelo que **ignora** `delivery_point_ref` e cai em `batata_commerce_shipping_cents`, que **sempre** levanta `pickup_point_required`. Resultado: **PUDO legítimo impossível** se a UI enviar `shipping_method=pickup`, apesar de helpers `is_pickup` e CPI `pickupBlocked` existirem. Workaround: etiquetar como `carrier`/`Envio DPD` + modality S2S + ref (funciona a 299–499 ¢).

Secundário: carrier **sem** delivery defaults para `shop_to_home` → sobretaxa vs S2S explícito (+150 ¢ no SKU leve testado).

---

## Achados (cego)

### F-243-01 — Pickup com PUDO inacessível via método `pickup`

| Campo | Valor |
|-------|-------|
| Severidade | **P1** |
| Impacto monetário | Perda de vendas PUDO / fricção checkout; risco de UI usar atalhos de método errados; **não** é underpay €0 (já bloqueado) |
| Causa | Quote filtra métodos DPD por substring; `pickup` excluído → `shipping_cents` raise incondicional; `is_pickup` **não** usado na quote |
| Esperado | `pickup` + `delivery_point_ref` → cotação S2S com peso |
| Observado | Erro `pickup_point_required` mesmo com ref; `Envio DPD`+S2S+ref → 499 ¢ |
| Prova | `PROVAS/NOVEL/probe_novel.json`, `PROVAS/C/def_quote_shipping.sql`, `def_batata_commerce_shipping_cents.sql` |
| Regressão | Teste: quote(`pickup`, lines, `{ref, modality:s2s}`) == quote(`carrier`, same); assert ≠ raise |

### F-243-02 — Carrier sem modality → S2H por omissão

| Campo | Valor |
|-------|-------|
| Severidade | **P2** |
| Impacto monetário | Sobretaxa comprador até **+1,50 €** (amostra 449 vs 299 ¢) se cliente omitir modality/ref |
| Causa | `else 'shop_to_home'` no CASE da quote |
| Esperado | Fail-closed ou S2S se houver ponto; ou exigir modality |
| Observado | bare carrier = S2H price |
| Prova | `PROVAS/NOVEL/probe_tip_live_bundle.json` `carrier_default_modality` |
| Regressão | quote carrier sem delivery deve erro ou documentar S2H explícito |

### F-243-03 — Guest session EXECUTE anon

| Campo | Valor |
|-------|-------|
| Severidade | **P2** |
| Impacto | Abuse sessão guest / rate residual |
| Causa | Grants `batata_commerce_guest_session_create` incluem anon |
| Esperado | Rate estrito / service ou auth |
| Observado | anon+authenticated |
| Prova | `PROVAS/E/probe_E.json`, `PROVAS/NOVEL/probe_novel.json` |
| Regressão | `has_function_privilege('anon', …)=false` ou rate assert |

---

## Controlos verificados OK (cego)

| Tema | Resultado |
|------|-----------|
| Proteção 65+5% half-up vs SQL | match 7/7 |
| Money-guard price/contract/paid/ship/`funds_hold` | presente |
| Bundle confirm fail-closed `bundle_total_below_catalog` | presente |
| Tip settle JWT | `forbidden_tip_settle` |
| Tip settle / payout / apply_tip / seal grants | sem anon/auth |
| Tip pending create | só postgres/service_role |
| Pickup ≠ €0 silencioso | raise `pickup_point_required` |
| Hand exact ≠ pickup (helpers) | hand false / pickup true |
| Attempts zombie `payment_processing` expired sem PI | **0** |
| Expire RPC | service_only |
| CPI `pickupBlocked` + tip edge default TEST resolve | presente (static) |
| Bags attempt Σ = total | amostras recentes OK |

---

## Limitações do cego

- Sem Stripe TEST E2E manual (colaboração João não solicitada — caminhos cobertos por SQL/static)  
- Sem mutação destrutiva PROD  
- Sem leitura prévia dos pacotes 239–241  

**Fim do relatório cego congelado.**
