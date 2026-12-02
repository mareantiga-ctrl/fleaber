-- Mission 274 — security/finance hardening (BATATA: non-destructive grants + FORCE RLS)
-- M273A-P1-002: revoke client EXECUTE on notify forgery RPC
-- F-273B-P3-002: revoke authenticated EXECUTE on wallet payout finish
-- M273A-P2-001: FORCE RLS on money tables (RLS already ON)

BEGIN;

-- Payout finish: body already forbids non-service; remove client EXECUTE surface.
REVOKE ALL ON FUNCTION public.batata_wallet_payout_finish(uuid, text, text, text, text)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.batata_wallet_payout_finish(uuid, text, text, text, text)
  TO service_role;

-- Notify forgery: only service_role / Edge should emit payout-sent notifications.
DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT p.oid, pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = 'batata_notify_wallet_payout_sent'
  LOOP
    EXECUTE format(
      'REVOKE ALL ON FUNCTION public.batata_notify_wallet_payout_sent(%s) FROM PUBLIC, anon, authenticated',
      r.args
    );
    EXECUTE format(
      'GRANT EXECUTE ON FUNCTION public.batata_notify_wallet_payout_sent(%s) TO service_role',
      r.args
    );
  END LOOP;
END $$;

-- FORCE RLS on core money tables (idempotent)
DO $$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'orders',
    'wallets',
    'wallet_transactions',
    'wallet_payout_ledger',
    'fleaber_commissions',
    'commerce_checkout_attempts',
    'commerce_checkout_holds',
    'stripe_webhook_events',
    'order_shipping_adjustments',
    'live_tips'
  ]
  LOOP
    IF to_regclass('public.' || t) IS NOT NULL THEN
      EXECUTE format('ALTER TABLE public.%I FORCE ROW LEVEL SECURITY', t);
    END IF;
  END LOOP;
END $$;

-- Soft guard: pago with positive amount should have Stripe refs for Stripe-like methods
-- (trigger WARNING-style via RAISE EXCEPTION only when clearly Stripe rail)
CREATE OR REPLACE FUNCTION public.batata_orders_guard_pago_stripe_refs()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NEW.status = 'pago'
     AND COALESCE(NEW.amount_paid_cents, 0) > 0
     AND COALESCE(NEW.payment_method, '') ~* 'stripe|App|Seguro Fleaber'
     AND COALESCE(NEW.stripe_payment_intent_id, '') = ''
     AND COALESCE(NEW.stripe_checkout_session_id, '') = ''
  THEN
    RAISE EXCEPTION 'batata_orders_guard: pago Stripe-like requires CS or PI'
      USING ERRCODE = 'check_violation';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_batata_orders_guard_pago_stripe_refs ON public.orders;
CREATE TRIGGER trg_batata_orders_guard_pago_stripe_refs
  BEFORE INSERT OR UPDATE OF status, amount_paid_cents, payment_method,
    stripe_payment_intent_id, stripe_checkout_session_id
  ON public.orders
  FOR EACH ROW
  EXECUTE FUNCTION public.batata_orders_guard_pago_stripe_refs();

REVOKE ALL ON FUNCTION public.batata_orders_guard_pago_stripe_refs() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.batata_orders_guard_pago_stripe_refs() TO postgres, service_role;

COMMIT;
