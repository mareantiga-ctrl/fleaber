-- ZIP 247 A1 — IDEMPOTENT HEAL SCRIPTS (DRY-RUN by default)
-- STOP: do NOT run against PROD without explicit GO + Stripe RO confirmation.
-- Pattern: BEGIN; SELECT preview; -- UPDATE only after GO; ROLLBACK unless APPLY.

-- =============================================================================
-- N01: pago + stripe_refund_id → cancelado_reembolsado
-- Prerequisite: Stripe refund.status = succeeded (TEST/LIVE matching PI mode).
-- =============================================================================
begin;
select id, status, amount_paid_cents, stripe_refund_id, stripe_refunded_at,
       wallet_release_processed_at, stock_units_applied
from public.orders
where lower(trim(status)) = 'pago'
  and nullif(trim(coalesce(stripe_refund_id, '')), '') is not null;

-- APPLY (gated):
-- update public.orders
-- set status = 'cancelado_reembolsado',
--     stripe_refunded_at = coalesce(stripe_refunded_at, timezone('utc', now()))
-- where lower(trim(status)) = 'pago'
--   and nullif(trim(coalesce(stripe_refund_id, '')), '') is not null
--   and id = '<uuid>'::uuid;  -- one row at a time
rollback;

-- =============================================================================
-- N02: mirror Stripe IDs from order → timed_out attempt
-- =============================================================================
begin;
select a.id as attempt_id, a.status as attempt_status,
       a.stripe_payment_intent_id as attempt_pi,
       o.id as order_id, o.status as order_status,
       o.stripe_payment_intent_id as order_pi,
       o.stripe_checkout_session_id as order_cs,
       o.stripe_refund_id
from public.commerce_checkout_attempts a
join public.orders o on o.checkout_attempt_id = a.id
where lower(trim(a.status)) = 'timed_out'
  and (
    nullif(trim(coalesce(o.stripe_payment_intent_id, '')), '') is not null
    or nullif(trim(coalesce(o.stripe_checkout_session_id, '')), '') is not null
  )
  and a.stripe_payment_intent_id is null
  and a.stripe_checkout_session_id is null;

-- APPLY (gated, one attempt):
-- update public.commerce_checkout_attempts a
-- set stripe_payment_intent_id = o.stripe_payment_intent_id,
--     stripe_checkout_session_id = o.stripe_checkout_session_id,
--     status = case
--       when nullif(trim(coalesce(o.stripe_refund_id,'')),'') is not null
--         then 'refunded_terminal'
--       when lower(trim(o.status)) in ('pago','enviado','entregue','concluido')
--         then 'paid'
--       else a.status
--     end,
--     updated_at = timezone('utc', now())
-- from public.orders o
-- where o.checkout_attempt_id = a.id
--   and a.id = '<uuid>'::uuid;
rollback;

-- =============================================================================
-- N03: S2H pago without address — NO auto-heal of address (PII invent forbidden)
-- Ops: contact buyer OR refund. Preview only.
-- =============================================================================
begin;
select id, status, amount_paid_cents, shipping_modality,
       delivery_line1, delivery_city, delivery_country,
       stripe_payment_intent_id, stripe_refund_id
from public.orders
where lower(trim(coalesce(shipping_modality, ''))) in ('shop_to_home', 'home')
  and lower(trim(status)) in ('pago', 'enviado', 'entregue')
  and (
    nullif(trim(coalesce(delivery_line1, '')), '') is null
    or nullif(trim(coalesce(delivery_city, '')), '') is null
    or nullif(trim(coalesce(delivery_country, '')), '') is null
  );
rollback;

-- =============================================================================
-- N04: pago amount_paid_cents null — classify then fill from attempt/PI
-- =============================================================================
begin;
select o.id, o.status, o.amount_paid_cents, o.payment_method,
       o.stripe_payment_intent_id, a.status as attempt_status, a.total_cents
from public.orders o
left join public.commerce_checkout_attempts a on a.id = o.checkout_attempt_id
where lower(trim(o.status)) = 'pago'
  and o.amount_paid_cents is null
order by o.created_at desc
limit 50;

-- APPLY only after classification + Stripe RO:
-- update public.orders o
-- set amount_paid_cents = a.total_cents
-- from public.commerce_checkout_attempts a
-- where a.id = o.checkout_attempt_id
--   and o.id = '<uuid>'::uuid
--   and o.amount_paid_cents is null
--   and a.total_cents is not null
--   and lower(trim(coalesce(o.payment_method,''))) in ('app', 'pagamento_na_app', 'hand', 'manual');
rollback;
