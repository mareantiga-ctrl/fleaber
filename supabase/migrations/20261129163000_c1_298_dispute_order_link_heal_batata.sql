-- C1-298 / F-A2-2972-002 — Heal stripe_disputes.order_id a partir do PI.

begin;

UPDATE public.stripe_disputes d
SET order_id = o.id,
    seller_id = coalesce(d.seller_id, o.seller_id)
FROM public.orders o
WHERE d.order_id IS NULL
  AND nullif(trim(d.payment_intent_id), '') IS NOT NULL
  AND o.stripe_payment_intent_id = d.payment_intent_id;

commit;
