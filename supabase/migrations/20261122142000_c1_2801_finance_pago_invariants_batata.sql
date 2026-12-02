-- Mission 280.1 / A2-F04 F05 F06 — prevent NEW inconsistent pago rows.
-- Do NOT mass-heal historical QA rows; quarantine IDs for ops visibility.

-- Align price_total to amount_paid_cents when entering pago (structural).
CREATE OR REPLACE FUNCTION public.batata_orders_align_price_total_on_pago()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF TG_OP NOT IN ('INSERT', 'UPDATE') THEN
    RETURN NEW;
  END IF;

  IF lower(trim(coalesce(NEW.status, ''))) = 'pago'
     AND coalesce(NEW.amount_paid_cents, 0) > 0
  THEN
    IF NEW.price_total IS NULL
       OR abs(round(coalesce(NEW.price_total, 0)::numeric * 100)
              - NEW.amount_paid_cents::numeric) > 1
    THEN
      NEW.price_total := round(NEW.amount_paid_cents::numeric / 100.0, 2);
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_batata_orders_align_price_total_on_pago ON public.orders;
CREATE TRIGGER trg_batata_orders_align_price_total_on_pago
  BEFORE INSERT OR UPDATE OF status, amount_paid_cents, price_total
  ON public.orders
  FOR EACH ROW
  EXECUTE FUNCTION public.batata_orders_align_price_total_on_pago();

REVOKE ALL ON FUNCTION public.batata_orders_align_price_total_on_pago()
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.batata_orders_align_price_total_on_pago()
  TO postgres, service_role;

-- Re-assert stripe refs guard (no role bypass) — already present; comment only.
COMMENT ON FUNCTION public.batata_orders_guard_pago_stripe_refs() IS
  '280.1: pago Stripe-like requires CS or PI; fires for all roles including service_role';

-- Quarantine historical QA residuals (no data wipe / no amount invent)
INSERT INTO public.ops_finance_quarantine(order_id, reason, mission, meta)
SELECT o.id,
       CASE
         WHEN o.amount_paid_cents IS NULL THEN 'HIST_PAGO_NULL_AMOUNT_PAID'
         WHEN coalesce(o.stripe_payment_intent_id, '') = ''
              AND coalesce(o.stripe_checkout_session_id, '') = ''
              AND lower(coalesce(o.payment_method, '')) ~ '(stripe|app|seguro)'
           THEN 'HIST_PAGO_STRIPE_NO_REFS'
         WHEN abs(round(coalesce(o.price_total, 0)::numeric * 100)
                  - coalesce(o.amount_paid_cents, 0)::numeric) > 1
           THEN 'HIST_PRICE_TOTAL_STALE_VS_AMOUNT_PAID'
         ELSE 'HIST_FINANCE_RESIDUAL'
       END,
       '280.1',
       jsonb_build_object(
         'price_total', o.price_total,
         'amount_paid_cents', o.amount_paid_cents,
         'payment_method', o.payment_method,
         'note', 'historical QA — not mass-healed'
       )
FROM public.orders o
WHERE o.status = 'pago'
  AND (
    o.amount_paid_cents IS NULL
    OR (
      lower(coalesce(o.payment_method, '')) ~ '(stripe|app|seguro)'
      AND coalesce(o.stripe_payment_intent_id, '') = ''
      AND coalesce(o.stripe_checkout_session_id, '') = ''
    )
    OR (
      o.amount_paid_cents IS NOT NULL
      AND o.price_total IS NOT NULL
      AND abs(round(o.price_total::numeric * 100) - o.amount_paid_cents::numeric) > 1
    )
  )
  AND NOT EXISTS (
    SELECT 1 FROM public.ops_finance_quarantine q WHERE q.order_id = o.id
  );

NOTIFY pgrst, 'reload schema';
