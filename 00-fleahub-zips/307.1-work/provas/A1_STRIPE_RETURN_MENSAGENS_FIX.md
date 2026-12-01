# A1 307.1 — F-A3-303-STRIPE-RETURN-HOME fix notes

**When:** 2026-12-01 (Europe/Lisbon)  
**NO-GO · Stripe TEST only**

## Owner observation (this cycle)

Post-pay guest Hosted Checkout **did not** land on purchase Mensagens.

## Settle (same cycle) — PASS

| Check | Result |
|-------|--------|
| Stripe CS | `complete` / `paid` / livemode=false / 328¢ |
| Order `65a3bde8-…` | `pago` · `amount_paid_cents=328` · guest_session set · buyer null |
| Stock product `b81db64e-…` | qty=0 · is_sold=true · stock_units_applied=1 |
| Webhook events | `webhook.checkout.session.settled` + `guest_settle_skip_chat` (by design) |
| Chat on settle | skipped for guest until claim login (architecture) |

Evidence: `A1_GUEST_PAY_MONITOR.json`, `A1_GUEST_PAY_DEEP_VERIFY.json`

## Root cause

1. `FFRoute(StripeReturn)` had **`requireAuth: true`** → guest redirected to **`/login`** before `_StripeReturnResolver` ran (felt like lost purchase / Home).
2. Master fallback after resolve was **`HomePageWidget`** when chat/order lookup failed.
3. CPI returnOptions used only `live_seller_id` — marketplace guest lacked `seller_id` on return URL.

## Code fix (branch `cursor/a1-guest-stripe-return-mensagens-d399`)

| File | Change |
|------|--------|
| `lib/flutter_flow/nav/nav.dart` | `requireAuth: false`; guest → `ListaConversas` + snackbar; auth → Mensagens with orderId/chat; **no Home fallback** |
| `supabase/functions/create-payment-intent/index.ts` | returnOptions `sellerId` = live_seller_id \|\| metadata.seller_id |

## Test notes (retest C3 / owner)

1. Guest Chrome anonymous → Hosted TEST pay → must open Hub `#/listaConversas?orderId=…` (not login, not Home).
2. Snackbar: pagamento confirmado + entrar para ver conversa (guest chat after claim).
3. Authenticated buyer → same return lands Mensagens / chat of that order.
4. Live tip/buy with liveId still returns to live player (unchanged).

Classification: **Corrigido aguarda reteste C3** (Hub publish + one fresh guest pay).
