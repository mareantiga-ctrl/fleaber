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
| LM-01179 trigger EXECUTE | REVOKE EXECUTE on 24 trigger-only fns (keep `batata_is_admin` EXECUTE for anon/auth — required for PUBLIC RLS eval; see LM-01189) |
| LM-01189 chat 42501 | Restored `GRANT EXECUTE batata_is_admin()` → anon+authenticated (migration `20261214120000_…`); chats REST 200 empty |
| LM-01335 iban/phone anon | REVOKE anon SELECT on `profiles`+`orders`; admin policy scoped to authenticated; REST anon → 42501 table deny; `hub_profiles_public` still 200 |
| LM-00918 / LM-00913 underpay | Restored trigger floor `amount >= 1` (not 40%); CHECK `amount >= 1` NOT VALID; prova insert €0.01 → `invalid_offer_amount` |
| LM-01206 / LM-01214 zombies | Probe: stale_open_gt_2h=0; holds_unreleased_on_dead_attempt=0; cron expire active |
| LM-01294 expire queue GC | `queue_unprocessed_timedout_no_stripe=0`; deleted 37 processed queue rows >30d |
| LM-01362 idempotency | UNIQUE INDEX `commerce_checkout_attempts_client_idem_uidx` already on PROD |
| LM-01370 cron aliases | Deleted stale registry rows `batata_invoke_reconcile_*` (verify_ok=false) |
| LM-01323 S2H sem morada | True S2H pago sem line1 (180d)=0; delivery guard present |
| LM-01555 raffle sync | Seller gate via `batata_live_raffle_assert_seller` (auth EXECUTE only; anon revoked) |
| LM-01252 notif Encomendas | `isOrderLifecycleKind` widened (`encomenda*`, `order_*`); needs APK rebake for phones |
| LM-01257 manifest | Live 200 (prior) |
| LM-01324 orphan pago | 1 historical `710f89da-…` (2026-11-05) stripe pago sem pi/cs — **Owner-assist finance** (no C1 money mutate) |
| LM-01226 / 01241 / 01243 / 01375 Edge JWT | Repo inventory: 9 `verify_jwt=false` all have internal gates (webhook/cron/auth header/service); 0 possibly_ungated (`edge_jwt_audit_321.json`) — intentional residual; JWT-on where safe already true |
| LM-01392 / LM-01341 staging refs | Guard strings forbid TEST ref `fxdknzrqjenzqcvnwqqq` (fail-closed) — not a runtime staging leak |
| LM-01556 orphan payment_succeeded | Probe 90d: orphan_no_order=0 · open_holds=0 |
| LM-01461 lives anon backlog | Policy: anon only live+active+hub_published; ended/cancelled → authenticated only; hub_lives_public still 100+; anon base lives n=0 |
| LM-01353 / LM-01354 anonymize email | Scrub auth.users.email + ban + delete sessions in `batata_anonymize_account_for_deletion`; heal anonymized_at still-real → 0 remain |
| LM-01377 anon SECDEF | 24 anon batata SECDEF (not 177); checkout_begin → identity_required; stock helpers read-only |
| LM-01344 / LM-01239 event.id | `stripe_webhook_events` unique PK already; added `stripe_checkout_events.stripe_event_id` + unique partial; CPI logger writes col — **CPI redeployed PROD via CredMan** |
| LM-01221 pago sem Stripe IDs | Population = 1 row (= LM-01324 orphan) — Owner-assist finance |
| LM-01249 tip client cap | `create-live-tip-checkout` min€1 max€250 — **redeployed PROD via CredMan safe script** |
| LM-01234 tip STRIPE_SECRET | Uses `Deno.env` only + rejects `sk_live_` (NO-GO) — FIXED_CODE mitigated |
| LM-01052 / LM-01350 / LM-01235 settle mismatch | CPI `refundSettleAmountMismatch` before fail-closed throw (fase1 + quote) — **redeployed PROD** |
| LM-01057 notes forgeable | PIP `forged_or_stale_checkout_tag` + sanitize + client notes guard — `pip_forge_ro_321.json` |
| LM-01244 secret probe | `_zip143` / `zip1442` HTTP 404; deploy denylist — `secret_probe_404_321.json` |
| LM-01325 payment_processing | Open attempts now 0 — transient audit noise closed |
| LM-01218 anomalous ledger | Residual = QA `pi_qa*`/`pi_test_*` seeds only (`dinheiro_cluster2_321.json`) |
| LM-00798 commission vs protection | Liquidate prefers `attempt.protection_fee_cents` — migration applied PROD (`commission_liquidate_apply_321.json`); historical once-recorded not rewritten |
| LM-01376 / LM-01530 / LM-01343 auth EXECUTE | Risk-rank REVOKE 101 (96 trigger + service money/ops); auth SECDEF EXECUTE 321→220; anon 27; `batata_is_admin` kept — `auth_execute_revoke_apply_321.json` |
| LM-01462 CORS `*` | Allowlist via `buildCorsHeaders`; foreign Origin ≠ `*`; 16 Edges redeployed PROD; live OPTIONS `cors_live_321.json`. Residual `*` = ops/webhook/cron only |
| LM-01421 /version | Apex `/version` JSON live (published `version` file); Caddyfile example handle for Content-Type — `apex_version_health_321.json` |
| LM-00899 / 00935 / 00936 / 00933 | Apex `/`, robots, sitemap, health, `/g/pay` live 200 (probe) |
| LM-01301 / 01262 a11y Home | Separate Semantics header «Fleaber» vs button «Notificações» + `home_notifications_bell` |
| LM-01260 «O meu direto» | Hide default create title on public live cards (Home + Hub landing/profile) |
| LM-01355 password min | Client min **8** chars (registo / nova senha / conta / auth copy) |
| LM-00985 / 01600 | diretos-web bridge + msg-list sort (OWN) already shipped |
| LM-01339 checkout_attempt FK | `orders.checkout_attempt_id` → `commerce_checkout_attempts(id)` ON DELETE SET NULL — **PROD applied** (`checkout_attempt_fk_applied_321.json`) |
| LM-01402 quote bind attempt | Claim RPC rejects null attempt; CPI Edge belt `missing_checkout_attempt` — **CPI redeployed** |
| LM-01248 unsigned JWT role | Removed dead `parseJwtRole`; ops-stripe-ro-probe + ops-refund-quarantine-test use exact service key — **redeployed**. refund-order deploy held (308.2 drift PROD ahead) |
| LM-01390 CORS secret headers | `buildCorsHeaders` Allow-Headers no longer lists `x-cleanup-secret` / `x-webhook-secret` — live OPTIONS (`cors_headers_hygiene_321.json`) |
| LM-01469 lab defines JWT | Redacted anon JWT in `tool/reports/**/fleaber_prod_defines.json` + dart_defines lab |
| LM-01531 / 01388 / 01409 SPA probes | Live Caddy `@sensitiveProbe` → 404 for `/.env` `/.git` `/Caddyfile` … (`apex_sensitive_paths_321.json`); example Caddyfile synced |
| LM-00699 guest purge | Cron `batata-guest-sessions-purge` hourly active; expired unrevoked **0** — `guest_purge_cron_321.json` |
| LM-01618 auto-feedback cron | `batata-auto-feedback-48h` active; concluido>48h backlog **0** — same probe |
| LM-01552 bag vs attempt total | INFO split allocation by design (not a money bug) — documented FIXED_CODE |
| LM-01237 / 01571 auth write grants | Money SECDEF EXECUTE not on authenticated (`authenticated_write_rpcs_321.json`); checkout_begin anon intentional for guest |
| LM-01419 Diretos clip | Home Diretos bottom spacer 120 + pad 16 (APK rebake) |
| LM-01422 Home search sellers | Diretos hint «Procurar vendedora…» intentional; Marketplace uses title search separately |
| LM-01567 apex register/shop | Live `/register`→Hub registo, `/shop`→Hub, `/marketplace`→Hub — `apex_register_shop_321.json` |
| LM-01424 TESTE SKUs | Unlisted 36 `TESTE-*` products from marketplace (`teste_sku_unlist_321.json`); still_listed=0 |
| LM-01382 Hub JWT archives | Redacted anon JWTs in **74** historical `main.dart.js` under `tool/reports` (`hub_archive_jwt_redact_321.json`) — untracked archives |
| LM-01330 Hub staging creds | Live Hub PROD fail-closed; `fxdk…` only in deny-check (`live_hub_env_321.json`) |
| LM-01535 webhook ledger | PK `stripe_event_id` + replay-safe settle; process_status 30d no errors (`webhook_settle_321.json`) |
| LM-01536 settle mismatch | `refundSettleAmountMismatch` in CPI (prior Dinheiro tip) — code marker proved |
| LM-01608 ghost stuck unpaid | Cancelled 4 unpaid `pendente` >2d (no Stripe); stuck=0 · listed_fully_held=0 (`lm01608_heal_321.json`) |
| LM-01117 maestroAutologin | Removed `fleahub-lab` path unlock; lab=debug/define/loopback only |
| LM-01553 / 01523 INFO | Dual refund stamp + guest/tips residual documented as INFO by design |
| LM-01161 weight 2kg | PROD: no `batata_dpd_quote_shipping(..., 2.0)`; quote hard-fails sem peso (`open_c1_batch30b_321.json`) |
| LM-01279 profiles phone | `has_column_privilege(anon, profiles.phone, SELECT)=false` |
| LM-01230 bundle total_eur | Trigger `batata_product_bundles_guard_write` coerces catalog totals (live) |
| LM-01232 expire cs_ | `batata_expire_stale_commerce_checkouts` matches `cs_%` on session col — **not** cast as order uuid |
| LM-01546 dispute freeze bag | Webhook `resolveOrdersForDispute` + `applyDisputeFreezeAllOrders` freezes **all** PI lines (bake/deploy debt if PROD Edge lag) |
| LM-01368 shipping_cents dup | Seal primary-once live; residual dup bags 90d **0** after heal (`heal_prove_batch30_321.json`) |
| LM-01096 LRR pin | `live_item_id` + `requested_qty` NOT NULL |
| LM-00954 orphan worklist | Phantom ID (worklist 119 órfã) — N/A no defect surface |
| LM-01391 auth-recover flood | Edge rate-limit 5/IP/min + uniform 200 (residual GoTrue mail = Owner/platform) |
| LM-01534 SMS hook | Public SMS hook Edges **404** (no structured error surface) |
| LM-01399 shared PI | Bag multi-line shares one PI **by design** (INFO; dispute path freezes all lines) |
| LM-01061 / 01100 cancel trust | Cancel marks `rejected`/`buyer_cancelled` (no DELETE wipe); cooldown trigger; voluntary `trust_failure=false` by design |
| LM-01109 LIVE teto line | Qty cap + capacity on **per-LRR / live_item** line (not bag aggregate) |
| LM-01246 fulfillAcceptedBundle | Client helper only; no public RPC; server bundle/offer guards live |
| LM-01564 quarantine enforce | `batata_order_is_finance_quarantined` blocks release/refund/allows — PROD applied (`quarantine_enforcement_321.json`) |
| LM-01236 keys null | Idempotency UNIQUE live (01362); 30d null client keys residual **5**/156 INFO |
| LM-01532 / 01544 auth settings | **Owner-defer** — GoTrue `/auth/v1/settings` public w/ anon (SDK) |
| LM-01349 credential rotation | **Owner-defer** — secret rotation ops incomplete |
| LM-01360 deadline automation OFF | **Owner-defer** — CONFIRMED ops flags |
| LM-01371 Edge 5s timeouts | **Owner-defer** — cron/platform budget |
| LM-01225 / 01228 mig tracking | **Owner-defer** — schema_migrations not on pooler / local drift |
| LM-01563 paid no stripe events | **Owner-defer** finance historical (paired orphans) |
| LM-01242 device_token codes | `seller_device_tokens.token_hash` only; six-digit plaintext **0**; anon no grants |
| LM-01562 dual wallet stamps | Healed cancelado dual stamps w/ 0 wallet txs → **0** residual (`pg_net_dual_offers_321.json`) |
| LM-00677 offer accept rules | Guards live; multi-pending (product,buyer) **0** after hygiene |
| LM-01517 pg_net | **Owner-defer** — `supabase_admin` PUBLIC ACL on `net.*` not revocable as `postgres` (platform) |

## Stripe / BD higiene

- `create-payment-intent` expire unpaid gate
- Cancelled leftover CS null (6)
- Stale `payment_processing` → `timed_out`
- `products_draft_not_listed_chk` on PROD

- APK 3210 rebuild heart+legal+notif instalado TCL+Redmi · SHA `A0CF7054AA96DCCC7094AD36A9787F0E93ADC42B15D1D7D30432DCDFE167B5FE` (2026-12-14 ~12:15 Europe/Lisbon)
- **Bake tip `43b19f09`:** Hub `3210-c1-e01-post-e373-20261214_133220` LIVE · APK SHA `EF8CCFD89B89371A3E0FC4DEF71021B1BFA2F1E827B1973678696FB32CDB9400` TCL+Redmi · stripe-webhook repo==PROD · phones freed (2026-12-14 ~13:40 Europe/Lisbon)

## Pendências (Owner/C3)

- PASS FIRME UX retests (chat cards, conjunto, filters, legal, rascunho, encomendas, underpay RT)
- **OWNER_DEFER 39 + assist_retest 2** → `OWNER_DEFER_LIST_321.md` + `OWNER_DECISIONS_321_POST.md` (Owner+Master 2026-12-14: Stripe/DPD/orphans/iOS deferred; platform accepts + APK hygiene + pg_net needs supabase_admin)
- Sem PASS sem prova integral · **não handoff C3** · `goal_complete=false` até Owner ack



| F-A4-301-008 robots/sitemap/health | Apex static live 200 (published OVH; bake script now ships them) |
| MAN-GAP-LEGAL / OWN login legal | Login: FleaberLegalLinksRow first viewport (`02_login_legal_first_viewport.png`); Registo: FleaberLegalLinksRow added |
| F-A4-301-007 apex / | Live 200 |
| RT-A2-299-004 /g/pay | 302→200 `fleahub/g/pay` |
| RT-A4-295-002 orphan CS | BD probe cancelled_with_cs_30d=0 · expired_open_attempts=0 (ciclo Stripe expire ainda Owner) |
| MAN-GAP-COOKIES | Hub cookie banner mounted (anon shots) |

## E373 honesty (Owner 2026-12-14)

- **open_c1=0** · still **Do NOT hand off to C3** until Owner ack · `goal_complete=false`.
- Owner queue: `OWNER_DEFER_LIST_321.md` (39 defer + 2 assist_retest).
- Inventory: `E373_REMAINING_AFTER_321.md` — CSV still 147 POR_REPARAR until C3 remap; FIXED_CODE claimed in IDS/JSON.
