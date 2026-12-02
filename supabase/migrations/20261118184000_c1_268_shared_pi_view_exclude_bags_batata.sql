-- Mission 268 — refine shared-PI ops view: bag multi-order settles legitimately
-- share one PaymentIntent (same checkout_attempt_id / session). Flag only
-- cross-bag / cross-buyer collisions.

DROP VIEW IF EXISTS public.batata_ops_shared_payment_intents;

CREATE VIEW public.batata_ops_shared_payment_intents
WITH (security_invoker = true)
AS
WITH paid AS (
  SELECT
    id,
    buyer_id,
    seller_id,
    stripe_payment_intent_id,
    checkout_attempt_id,
    created_at,
    coalesce(nullif(checkout_attempt_id::text, ''), stripe_payment_intent_id) AS bag_key
  FROM public.orders
  WHERE lower(coalesce(status, '')) IN ('pago', 'paid')
    AND coalesce(nullif(stripe_payment_intent_id, ''), '') <> ''
),
agg AS (
  SELECT
    stripe_payment_intent_id,
    count(*)::int AS pago_orders,
    count(DISTINCT buyer_id)::int AS distinct_buyers,
    count(DISTINCT bag_key)::int AS distinct_bag_keys,
    array_agg(id ORDER BY created_at) AS order_ids,
    min(created_at) AS first_at,
    max(created_at) AS last_at
  FROM paid
  GROUP BY stripe_payment_intent_id
)
SELECT *
FROM agg
WHERE pago_orders > 1
  AND (
    distinct_buyers > 1
    OR distinct_bag_keys > 1
  );

REVOKE ALL ON public.batata_ops_shared_payment_intents FROM PUBLIC;
GRANT SELECT ON public.batata_ops_shared_payment_intents TO service_role;

COMMENT ON VIEW public.batata_ops_shared_payment_intents IS
  'ZIP268: shared PI across pago orders excluding same-bag checkout siblings.';
