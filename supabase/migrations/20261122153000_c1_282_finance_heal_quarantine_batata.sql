-- Mission 282 / A2-281-F03..F06 + bag ship heal F01 historical (TEST only)
-- Quarantine / heal without inventing Stripe refs or wiping QA proof.
-- BATATA: ops_stripe_mode=test only; no LIVE money.

BEGIN;

-- Ensure quarantine table exists (280.1 may have created it)
CREATE TABLE IF NOT EXISTS public.batata_finance_quarantine (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid,
  live_item_id uuid,
  reason text NOT NULL,
  detail jsonb NOT NULL DEFAULT '{}'::jsonb,
  mission text NOT NULL DEFAULT '282',
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

ALTER TABLE public.batata_finance_quarantine ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.batata_finance_quarantine FORCE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.batata_finance_quarantine FROM anon, authenticated;
GRANT ALL ON TABLE public.batata_finance_quarantine TO service_role;

-- F03: double-pago live_item → quarantine note (keep both pago rows as QA proof)
INSERT INTO public.batata_finance_quarantine (order_id, live_item_id, reason, detail, mission)
SELECT o.id, o.live_item_id, 'A2-281-F03_double_pago_live_item',
       jsonb_build_object(
         'live_item_id', o.live_item_id,
         'order_id', o.id,
         'amount_paid_cents', o.amount_paid_cents,
         'status', o.status,
         'note', 'historical double pago; guard blocks 3rd; item marked sold'
       ),
       '282'
FROM public.orders o
WHERE o.live_item_id IN (
  SELECT live_item_id FROM public.orders
  WHERE live_item_id IS NOT NULL
    AND lower(trim(status)) IN ('pago', 'paid', 'completed')
  GROUP BY live_item_id
  HAVING count(*) >= 2
)
AND NOT EXISTS (
  SELECT 1 FROM public.batata_finance_quarantine q
  WHERE q.order_id = o.id AND q.reason = 'A2-281-F03_double_pago_live_item'
);

-- Heal live_item status only for double-pago historical fixtures (keep QA rows)
UPDATE public.live_items li
SET status = 'sold'
WHERE li.id IN (
  SELECT o.live_item_id
  FROM public.orders o
  WHERE o.live_item_id IS NOT NULL
    AND lower(trim(o.status)) IN ('pago', 'paid', 'completed')
    AND coalesce(o.ops_stripe_mode, 'test') IS DISTINCT FROM 'live'
  GROUP BY o.live_item_id
  HAVING count(*) >= 2
)
AND lower(trim(coalesce(li.status, ''))) IN ('available', 'reserved', '');

-- F04: align price_total from amount_paid when grossly stale (euros snapshot)
UPDATE public.orders o
SET price_total = round(o.amount_paid_cents::numeric / 100.0, 2)
WHERE lower(trim(o.status)) IN ('pago', 'paid', 'completed')
  AND o.amount_paid_cents IS NOT NULL
  AND o.amount_paid_cents > 0
  AND coalesce(o.ops_stripe_mode, 'test') IS DISTINCT FROM 'live'
  AND (
    o.price_total IS NULL
    OR abs(coalesce(o.price_total, 0) - (o.amount_paid_cents::numeric / 100.0)) > 0.05
  );

-- F05: quarantine pago without PI/CS (do not invent refs)
INSERT INTO public.batata_finance_quarantine (order_id, reason, detail, mission)
SELECT o.id, 'A2-281-F05_pago_no_pi_cs',
       jsonb_build_object(
         'amount_paid_cents', o.amount_paid_cents,
         'payment_method', o.payment_method,
         'created_at', o.created_at
       ),
       '282'
FROM public.orders o
WHERE lower(trim(o.status)) IN ('pago', 'paid', 'completed')
  AND coalesce(nullif(trim(o.stripe_payment_intent_id), ''), '') = ''
  AND coalesce(nullif(trim(o.stripe_checkout_session_id), ''), '') = ''
  AND coalesce(o.ops_stripe_mode, 'test') IS DISTINCT FROM 'live'
  AND NOT exists (
    SELECT 1 FROM public.batata_finance_quarantine q
    WHERE q.order_id = o.id AND q.reason = 'A2-281-F05_pago_no_pi_cs'
  );

-- F06: quarantine amount_paid null on pago
INSERT INTO public.batata_finance_quarantine (order_id, reason, detail, mission)
SELECT o.id, 'A2-281-F06_pago_amount_null',
       jsonb_build_object(
         'price_total', o.price_total,
         'payment_method', o.payment_method,
         'created_at', o.created_at
       ),
       '282'
FROM public.orders o
WHERE lower(trim(o.status)) IN ('pago', 'paid', 'completed')
  AND o.amount_paid_cents IS NULL
  AND coalesce(o.ops_stripe_mode, 'test') IS DISTINCT FROM 'live'
  AND NOT exists (
    SELECT 1 FROM public.batata_finance_quarantine q
    WHERE q.order_id = o.id AND q.reason = 'A2-281-F06_pago_amount_null'
  );

-- F01 historical: bag PI where Σ ship > max → zero siblings (keep primary max)
WITH bag AS (
  SELECT stripe_payment_intent_id AS pi,
         max(coalesce(shipping_cents_charged, 0)) AS max_ship
  FROM public.orders
  WHERE status IN ('pago', 'paid', 'completed')
    AND stripe_payment_intent_id IS NOT NULL
    AND stripe_payment_intent_id LIKE 'pi_%'
    AND coalesce(ops_stripe_mode, 'test') IS DISTINCT FROM 'live'
  GROUP BY stripe_payment_intent_id
  HAVING count(*) >= 2
     AND sum(coalesce(shipping_cents_charged, 0)) > max(coalesce(shipping_cents_charged, 0))
     AND max(coalesce(shipping_cents_charged, 0)) > 0
),
ranked AS (
  SELECT o.id,
         o.stripe_payment_intent_id,
         o.shipping_cents_charged,
         row_number() OVER (
           PARTITION BY o.stripe_payment_intent_id
           ORDER BY o.created_at NULLS LAST, o.id
         ) AS rn,
         b.max_ship
  FROM public.orders o
  JOIN bag b ON b.pi = o.stripe_payment_intent_id
)
UPDATE public.orders o
SET shipping_cents_charged = CASE
      WHEN r.rn = 1 THEN r.max_ship
      ELSE 0
    END
FROM ranked r
WHERE o.id = r.id
  AND coalesce(o.shipping_cents_charged, -1) IS DISTINCT FROM
      (CASE WHEN r.rn = 1 THEN r.max_ship ELSE 0 END);

-- Mark F02 zombie attempts past grace as payment_abandoned when queue exhausted
-- (reconcile Edge also force-expires; this is DB hygiene for stuck queue rows)
UPDATE public.commerce_checkout_attempts a
SET status = 'payment_abandoned',
    updated_at = timezone('utc', now())
WHERE a.id IN (
  SELECT q.attempt_id
  FROM public.commerce_checkout_expire_queue q
  WHERE q.processed_at IS NULL
    AND coalesce(q.attempt_count, 0) >= 12
    AND coalesce(q.last_error, '') LIKE '%session_open%'
)
AND lower(trim(coalesce(a.status, ''))) IN (
  'payment_processing', 'payment_started_valid', 'drafted'
);

UPDATE public.commerce_checkout_expire_queue q
SET processed_at = timezone('utc', now()),
    last_error = coalesce(last_error, '') || ';282_max_age_abandon'
WHERE q.processed_at IS NULL
  AND coalesce(q.attempt_count, 0) >= 12
  AND coalesce(q.last_error, '') LIKE '%session_open%';

COMMIT;
