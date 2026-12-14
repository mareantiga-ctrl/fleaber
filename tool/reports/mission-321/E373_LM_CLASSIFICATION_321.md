# E373 LM classification — Mission 321

Total POR_REPARAR rows: **147**

## Summary

- `needs_triage`: 78
- `code_priority`: 45
- `code_candidate`: 16
- `owner_assist_retest`: 8

## code_priority (fix next)

- `LM-00683` · Checkout e pagamentos · Expire Stripe session on cancel · in_IDS=False
- `LM-00684` · Encomendas · Resume pending pay · in_IDS=False
- `LM-00719` · Auditoria 297 · RT-SESSION-EXPIRE-RESUME · in_IDS=False
- `LM-00806` · A3 297.3 · search OK; dedicated filter sheet not found · in_IDS=True
- `LM-00899` · A2 money · apex /g/pay 404 · in_IDS=False
- `LM-00906` · A3 299 · RT-A3-299-FILTER-SHEET · in_IDS=True
- `LM-00918` · A4 blind · buyer REST underpay offer · in_IDS=False
- `LM-00933` · 301_novo · stripe-success/cancel → landing/Diretos; /g/pay SPA soft-404 · in_IDS=False
- `LM-00935` · 301_novo · apex / 404 (deploy gap) · in_IDS=True
- `LM-00936` · 301_novo · robots/sitemap/legal/health 404 · in_IDS=True
- `LM-00954` · Checkout · Cancel deixa CS aberta; pay cobrado sem encomenda · in_IDS=False
- `LM-00976` · CIC-08-LEGAL-AJUDA-ADMIN · Índice legal: privacidade, termos, reembolsos, cookies, eliminação de conta · in_IDS=True
- `LM-00977` · CIC-08-LEGAL-AJUDA-ADMIN · Banner de consentimento de cookies no Hub (preferência guardada) · in_IDS=True
- `LM-01179` · Segurança · grants/RLS/RPC · Grants TABLE excessivos (INSERT/UPDATE/DELETE/TRUNCATE) a `anon` em tabelas críticas · in_IDS=True
- `LM-01189` · Mensagens · chat/ofertas/notificações · Chat erro 42501 preview · in_IDS=False
- `LM-01206` · Checkout · reservas/stock/expire · Attempts zombie · in_IDS=False
- `LM-01214` · Checkout · reservas/stock/expire · População zombi confirmada: attempts + holds pós-expiry · in_IDS=False
- `LM-01223` · Segurança · grants/RLS/RPC · Grants DML anon/auth em tabelas sensíveis · in_IDS=True
- `LM-01226` · Segurança · grants/RLS/RPC · verify_jwt=false em muitas Edges · in_IDS=False
- `LM-01241` · Segurança · grants/RLS/RPC · Frota Edge JWT off · in_IDS=False
- `LM-01243` · Segurança · grants/RLS/RPC · Ops verify_jwt=false · in_IDS=False
- `LM-01252` · Mensagens · chat/ofertas/notificações · Tap notif «Encomendas» cai na Home Diretos · in_IDS=False
- `LM-01257` · FleaHub · web/deeplinks/UX · manifest.json 404 · in_IDS=False
- `LM-01294` · Checkout · reservas/stock/expire · No GC for queue rows when attempt already timed_out without Stripe IDs · in_IDS=False
- `LM-01301` · Mensagens · chat/ofertas/notificações · Header Home a11y «Fleaber / Notificações» — **CONHECIDA/polish** · in_IDS=False
- `LM-01323` · Dinheiro · Stripe/carteira/reembolso · P1 · S2H pago sem morada · in_IDS=False
- `LM-01324` · Dinheiro · Stripe/carteira/reembolso · P2 · Orphan pago payment_method=stripe sem pi_/cs_ · in_IDS=False
- `LM-01335` · Segurança · grants/RLS/RPC · Privilegios de coluna iban/phone a anon · in_IDS=False
- `LM-01353` · Segurança · grants/RLS/RPC · Auth email retained (non-placeholder) after anonymized+banned account · in_IDS=False
- `LM-01362` · Checkout · reservas/stock/expire · P2 — Checkout attempt idempotency not DB-unique (CONFIRMED schema) · in_IDS=False
- `LM-01370` · Checkout · reservas/stock/expire · P2 — Cron install registry stale function-named aliases · in_IDS=False
- `LM-01375` · Segurança · grants/RLS/RPC · Broad Edge `verify_jwt = false` surface · in_IDS=False
- `LM-01376` · Segurança · grants/RLS/RPC · 434 SECURITY DEFINER functions in `public` · in_IDS=False
- `LM-01377` · Segurança · grants/RLS/RPC · 177 `batata_*` RPCs EXECUTEable by `anon` · in_IDS=False
- `LM-01381` · Segurança · grants/RLS/RPC · Long-lived anon JWT (exp year 2104) in Hub + APK · in_IDS=False
- `LM-01382` · Segurança · grants/RLS/RPC · Historical Hub backups embed staging+prod anon JWTs · in_IDS=False
- `LM-01392` · Mensagens · chat/ofertas/notificações · Staging project ref strings in production Hub/APK (guard messages) · in_IDS=False
- `LM-01402` · Checkout · reservas/stock/expire · MEDIUM — Quote bind without `checkout_attempt_id` · in_IDS=False
- `LM-01421` · FleaHub · web/deeplinks/UX · Root health/version endpoints inconsistent (HOST) · in_IDS=False
- `LM-01461` · Segurança · grants/RLS/RPC · authenticated without JWT reads lives n=23 · in_IDS=False
- `LM-01462` · Segurança · grants/RLS/RPC · Most Edge functions reflect Access-Control-Allow-Origin: * (source scan 35/44). Mitigated when endpo · in_IDS=False
- `LM-01469` · Segurança · grants/RLS/RPC · PROD anon JWT appears in tool/reports lab define JSON files (publishable but rotation hygiene) · in_IDS=False
- `LM-01530` · Segurança · grants/RLS/RPC · Large authenticated EXECUTE surface on service-oriented SECDEFs · in_IDS=False
- `LM-01555` · Segurança · grants/RLS/RPC · `batata_live_raffle_sync_product_qty` auth EXECUTE sem gate · in_IDS=False
- `LM-01556` · Dinheiro · Stripe/carteira/reembolso · Orphan payment_succeeded / holds consumed / order missing · in_IDS=False

## code_candidate (sample 40)

- `LM-00913` · A4 299 · Buyer REST INSERT product_offers underpay (€0.01) without chat
- `LM-01088` · Outros · Botão Confirmar visível com morada incompleta
- `LM-01109` · Checkout · reservas/stock/expire · P3 — Teto LIVE pilot por linha, não por bag
- `LM-01230` · Checkout · reservas/stock/expire · bundle total_eur (242 B)
- `LM-01232` · Checkout · reservas/stock/expire · expire sees order cs_ (242 D)
- `LM-01237` · Segurança · grants/RLS/RPC · RPCs autenticadas alargam writes
- `LM-01339` · Checkout · reservas/stock/expire · M249 orders lack `checkout_attempt_id` FK
- `LM-01341` · Segurança · grants/RLS/RPC · Staging ref `fxdknzrqjenzqcvnwqqq` still embedded in Hub JS + APK `libapp.so` (9 hits). No staging J
- `LM-01343` · Segurança · grants/RLS/RPC · 180 anon / 260 authenticated EXECUTE grants on SECURITY DEFINER public functions; money-critical tip
- `LM-01344` · Dinheiro · Stripe/carteira/reembolso · `stripe_checkout_events` has no Stripe `event_id` column/unique; idempotency appears to rely on `bat
- `LM-01354` · Contas · auth/perfil · No explicit session revoke after Auth ban on deletion
- `LM-01552` · Checkout · reservas/stock/expire · INFO — Bag per-order vs attempt_total “mismatch” is split allocation
- `LM-01564` · Outros · Quarantine 12 sem enforcement SQL; 2 commissions overlap
- `LM-01565` · Checkout · reservas/stock/expire · AASA TEAMID placeholder
- `LM-01571` · Segurança · grants/RLS/RPC · Grants amplos mitigados por RLS
- `LM-01600` · Mensagens · Lista Mensagens não sobe no cancel

## owner_defer_dpd


## owner_assist_retest

Count: 8 (Owner/C3 after FIXED_CODE)

## needs_triage

Count: 78
