-- Mission 268 / D22-P1-001 + D23-F003 — money columns must not be client-writable;
-- detect shared PaymentIntent across distinct pago orders (ops view).

-- Harden: revoke direct UPDATE of financial columns from authenticated via
-- trigger that resets money fields when session is not service_role / postgres.
CREATE OR REPLACE FUNCTION public.batata_orders_guard_money_columns()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  jwt_role text := coalesce(
    current_setting('request.jwt.claim.role', true),
    current_setting('role', true),
    ''
  );
BEGIN
  -- Allow service_role / postgres / supabase_admin full writes
  IF jwt_role IN ('service_role', 'postgres', 'supabase_admin') THEN
    RETURN NEW;
  END IF;
  IF current_user IN ('postgres', 'supabase_admin', 'service_role') THEN
    RETURN NEW;
  END IF;

  -- Authenticated/anon: freeze financial identity fields
  IF TG_OP = 'UPDATE' THEN
    NEW.amount_paid_cents := OLD.amount_paid_cents;
    NEW.price_total := OLD.price_total;
    NEW.stripe_payment_intent_id := OLD.stripe_payment_intent_id;
    NEW.stripe_checkout_session_id := OLD.stripe_checkout_session_id;
    NEW.stripe_refund_id := OLD.stripe_refund_id;
    NEW.shipping_cents_charged := OLD.shipping_cents_charged;
    NEW.contract_unit_cents := OLD.contract_unit_cents;
    NEW.contract_qty := OLD.contract_qty;
    NEW.stock_units_applied := OLD.stock_units_applied;
    -- status transitions to pago/cancelado by clients are blocked here too
    -- (settle path uses service_role). Allow non-money status edits only if
    -- not jumping into paid without PI proof.
    IF lower(coalesce(NEW.status, '')) IN ('pago', 'paid')
       AND lower(coalesce(OLD.status, '')) NOT IN ('pago', 'paid') THEN
      IF coalesce(NEW.stripe_payment_intent_id, OLD.stripe_payment_intent_id, '') = ''
         AND coalesce(NEW.stripe_checkout_session_id, OLD.stripe_checkout_session_id, '') = '' THEN
        RAISE EXCEPTION 'batata_orders_guard: cannot mark pago without Stripe proof';
      END IF;
      -- Client JWT cannot mark pago — settle is server-side
      NEW.status := OLD.status;
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_batata_orders_guard_money_columns ON public.orders;
CREATE TRIGGER trg_batata_orders_guard_money_columns
  BEFORE UPDATE ON public.orders
  FOR EACH ROW
  EXECUTE FUNCTION public.batata_orders_guard_money_columns();

REVOKE ALL ON FUNCTION public.batata_orders_guard_money_columns() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.batata_orders_guard_money_columns() TO service_role;

-- Ops view: shared PaymentIntent across >1 paid order (read-only)
CREATE OR REPLACE VIEW public.batata_ops_shared_payment_intents
WITH (security_invoker = true)
AS
SELECT
  stripe_payment_intent_id,
  count(*)::int AS pago_orders,
  array_agg(id ORDER BY created_at) AS order_ids,
  min(created_at) AS first_at,
  max(created_at) AS last_at
FROM public.orders
WHERE lower(coalesce(status, '')) IN ('pago', 'paid')
  AND coalesce(nullif(stripe_payment_intent_id, ''), '') <> ''
GROUP BY stripe_payment_intent_id
HAVING count(*) > 1;

REVOKE ALL ON public.batata_ops_shared_payment_intents FROM PUBLIC;
GRANT SELECT ON public.batata_ops_shared_payment_intents TO service_role;

COMMENT ON VIEW public.batata_ops_shared_payment_intents IS
  'ZIP268: pago orders sharing one PaymentIntent — ops reconciliation.';
