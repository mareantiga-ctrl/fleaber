# Missão 321 — Triagem estrutural E373 (C1)

**Fonte:** `00-fleahub-zips/309-C3-E373-MASTER-POS-320C1.zip`  
**Base tip:** `34db5c3` (320 + Owner 25 photos)  
**Branch:** `cursor/mission-321-c1-e01-8900`  
**Gate:** NO-GO · Stripe TEST · DPD comercial OFF · PROD only

## Placar LM (E373)

| Cat | N |
|---|---:|
| POR REPARAR | 158 (FAILs CSV 147) |
| REPARADO→RETESTAR | 9 |
| INVESTIGAR | 8 |
| FALTA TESTAR | 196 |

## Clusters estruturais (não remendo por LM)

### C1 — Chat system cards (1 cartão activo / encomenda)
**OWNs:** OFFER-ACCEPT-MULTI-CARD, HAND-CHAT-DUP-CARDS, CHAT-CARDS-DUP-ALL, OFFER-CHAT-STALE-AFTER-PAY, CHAT-HEADER-PRICE-LIST-NOT-OFFER  
**Prova visual:** E158 (2 cards + 2× Cancelar), E162 (2× concluído + 2× Avaliar)  
**Causa provável:** mensagens JSON de sistema renderizadas **e** card de gestão injectado / sticky CTA no mesmo estado; header usa `products.price` em vez de offer aceite.  
**Fix estrutural:** um renderer de estado de encomenda no chat (timeline); omitir bolhas/CTAs antigas do mesmo `order_id`; sticky só se não houver CTA no card activo; header = preço contratado.

### C2 — Stripe / cancel / resume / expire
**LMs:** 00683, 00684, 00719, 00933, 00954, 01052, 01206, 01214, 01232, 01294, …  
**Fix:** pipeline único attempt→session→order (expire/cancel limpa CS+holds; resume só com attempt válido; `/g/pay` + stripe-success/cancel routes).

### C3 — Stock / reservas / oversell
**LMs:** 01090, 01109, 01230, 01240, OWN STOCK-HELD-AFTER-CANCELLED  
**Fix:** holds libertados no cancel/expire; quantity coerente BD↔UI.

### C4 — Segurança grants/RLS/Edges
**LMs:** 01179, 01223, 01226, 01237, 01241, 01243, 01335, 01343…  
**Fix:** revogar grants excessivos; JWT on onde obrigatório (sem reabrir buracos).

### C5 — Legal Hub (cookies + footer + anónimo)
**OWNs:** COOKIE-BANNER, LEGAL-FOOTER-OPENS-HOME, LEGAL-ANON-OPENS-CONTA-SHELL  
**Fix:** pacote único shell Hub.

### C6 — Marketplace UX
**OWNs:** MKT-HEART-OPENS-PDP, CONJUNTO-RESERVAR-BELOW-FOLD, GRAVADO-RESERVAR-SOLD; filtros E232 (implementar — goal Owner); rascunhos; morada LM-01088; sort msgs OWN-MSG-LIST-SORT-ON-CANCEL; refs Com erros.

### C7 — Polish / a11y / home
**LMs:** 01262, 01301, 01419, 01422 — depois dos clusters críticos.

## Decisões Owner neste goal (fecham perguntas Master E371)

| # | Decisão |
|---|---|
| Cards | 1 cartão activo por encomenda App+Hub; preço negociado; só acções aplicáveis |
| Filtros / favoritos / rascunhos / moradas / sort / legais | Implementar |
| Ficha pública preço lista | Não mexer (já N/A_DONO) |
| Etiqueta DPD real | Não (DPD OFF / NO-GO) |
| Testes que precisam Owner | Deferir a C3 — não gastar recursos |

## Ordem de execução

1. C1 chat cards + header preço  
2. C2 Stripe/cancel  
3. C3 stock/holds  
4. C5 legal + C6 UX  
5. C4 segurança amostral segura  
6. Bake Hub `321-C1-E01` + APK `3210` · ZIP cumulativo
