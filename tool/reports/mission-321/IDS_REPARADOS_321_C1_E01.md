# IDs reparados — 321-C1-E01 (FIXED_CODE, sem PASS FIRME)

Estado: **FIXED_CODE / higiene BD** — promoção a PASS FIRME só com prova Owner/C3.

## OWNs / clusters

| ID | Reparação |
|---|---|
| OWN-E86-OFFER-ACCEPT-MULTI-CARD | 1 cartão activo / encomenda (chat dedupe + management card) |
| OWN-E86-HAND-CHAT-DUP-CARDS | Idem + kinds mão/receção |
| OWN-E86-CHAT-CARDS-DUP-ALL | Idem |
| OWN-E86-OFFER-CHAT-STALE-AFTER-PAY | Card/estado alinhado pós-pago |
| OWN-E86-CHAT-HEADER-PRICE-LIST-NOT-OFFER | Header preço negociado |
| OWN-E86-COOKIE-BANNER-NOT-MOUNTED | Banner cookies Hub |
| OWN-E86-LEGAL-FOOTER-OPENS-HOME | Legal pages públicas |
| OWN-E86-LEGAL-ANON-OPENS-CONTA-SHELL | Shell anónimo legal |
| OWN-E86-MKT-HEART-OPENS-PDP | Heart = favorito (não PDP) — Hub bake `bae10cbf` / `3210-c1-e01-post-e373-20261214_110259` · prova anon snackbar + stay marketplace (`45_post_heart_v2.png`) · ≠ PASS FIRME Owner |
| OWN-E86-SEARCH-CARD-OPENS-GRAVADO | Search → PDP via product_id |
| OWN-E86-DIRETOS-WEB-ROUTE-HOME | `/diretos-web` bridge |
| OWN-E86-AUTO-FEEDBACK-CRON-MISSING | Cron `batata-auto-feedback-48h` |
| OWN-E86-STOCK-HELD-AFTER-CANCELLED-OR-UNPAID | Expire unpaid + CS cleanup + stale attempt |
| OWN-E86-NOTIF-ENCOMENDAS-NO-NAV | `bindNavContext` |
| OWN-E86-HUB-NOVO-ANUNCIO-FOTO-GALERIA | Web gallery mime |
| OWN-E86-GRAVADO-RESERVAR-SOLD | Hide Reservar when sold |
| OWN-E86-MSG-LIST-SORT-ON-CANCEL | `last_message_time` bump + allowlist |
| OWN-E86-CONJUNTO-RESERVAR-BELOW-FOLD | Sticky Ver conjunto Hub CTA |
| OWN-E86-ANUNCIOS-REFS-COM-ERROS | Higiene draft∧listed + CHECK constraint |
| FECHO E371 §6/§20 Encomendas dup Envio | Post-purchase sem repetir «Envio: DPD» |
| FECHO E371 §10 Rascunhos | GUARDAR RASCUNHO |
| LM-01088 morada | Confirmar gated on addressComplete |
| DPD create NO-GO | Preload `dpd_create_enabled=false` → sem botão Gerar |
| LM-00056 registo confirma email | Diálogo «Confirma o email» → Entrar (não snackbar erro) |
| OWN-E86-LEGAL-* links login/registo | FleaberLegalLinksRow in-app (não privacy.html→home) |
| OWN-E86-LEGAL data-deletion anon | publicKinds +data-deletion/contacts/about (sem shell Conta) |
| LM-00806 / LM-00906 App filtros | Home Marketplace Filtros sheet (parity Hub) |
| LM-00953 / OWN CP Porto | Edge pt-postal-resolve Porto OK (probe 321) |
| LM-01179 / LM-01223 anon DML | REVOKE INSERT/UPDATE/DELETE all residual public tables for anon (3 batches; SELECT where needed) |
| LM-01179 FORCE RLS restante | FORCE RLS on 94 public tables (missing_force 94→0; total forced 127) |
| LM-01179 trigger EXECUTE | REVOKE EXECUTE on 24 trigger-only fns + batata_is_admin from anon/auth/PUBLIC |

## Stripe / BD higiene

- `create-payment-intent` expire unpaid gate
- Cancelled leftover CS null (6)
- Stale `payment_processing` → `timed_out`
- `products_draft_not_listed_chk` on PROD

- APK 3210 rebuild heart-fix instalado TCL+Redmi · SHA `7EC07BC69B6E846FB4D3258B14E1652ADF39230238A6400C689BCAAAB2348201` (2026-12-14 11:16 Europe/Lisbon)

## Pendências (Owner/C3)

- PASS FIRME UX retests (chat cards, conjunto, filters, legal, rascunho, encomendas)
- APK 3210 instalado em TCL + Redmi a698 · ambos libertados (2026-12-14)
- Sem PASS sem prova integral



| F-A4-301-008 robots/sitemap/health | Apex static live 200 (published OVH; bake script now ships them) |
| MAN-GAP-LEGAL / OWN login legal | Login: FleaberLegalLinksRow first viewport (`02_login_legal_first_viewport.png`); Registo: FleaberLegalLinksRow added |
| F-A4-301-007 apex / | Live 200 |
| RT-A2-299-004 /g/pay | 302→200 `fleahub/g/pay` |
| RT-A4-295-002 orphan CS | BD probe cancelled_with_cs_30d=0 · expired_open_attempts=0 (ciclo Stripe expire ainda Owner) |
| MAN-GAP-COOKIES | Hub cookie banner mounted (anon shots) |

## E373 honesty (Owner 2026-12-14)

- Do **not** hand to C3 until POR_REPARAR code work exhausted (Owner-defer: DPD real labels; PASS FIRME).
- Inventory: `tool/reports/mission-321/E373_REMAINING_AFTER_321.md` — **147** LM rows still POR_REPARAR in E373 CSV; **19/19** OWNs FIXED_CODE-claimed in IDS; **12** FAIL_ATUAL priority (several now FIXED_CODE/live).
