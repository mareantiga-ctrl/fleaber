-- C1-294: não empilhar holds técnicos do mesmo comprador no mesmo SKU.
-- Cada novo begin liberta holds activos anteriores; cancelar encomenda liberta o hold.

CREATE OR REPLACE FUNCTION public.batata_commerce_release_buyer_product_active_holds(
  p_buyer_id uuid,
  p_guest_session_id uuid,
  p_product_id uuid,
  p_keep_attempt_id uuid DEFAULT NULL
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_n int := 0;
BEGIN
  IF p_product_id IS NULL THEN
    RETURN 0;
  END IF;
  IF p_buyer_id IS NULL AND p_guest_session_id IS NULL THEN
    RETURN 0;
  END IF;

  UPDATE public.commerce_checkout_holds h
  SET status = 'released',
      released_at = timezone('utc', now())
  WHERE h.product_id = p_product_id
    AND h.status = 'active'
    AND h.released_at IS NULL
    AND (p_keep_attempt_id IS NULL OR h.attempt_id IS DISTINCT FROM p_keep_attempt_id)
    AND (
      (p_buyer_id IS NOT NULL AND h.buyer_id = p_buyer_id)
      OR (p_guest_session_id IS NOT NULL AND h.guest_session_id = p_guest_session_id)
    );

  GET DIAGNOSTICS v_n = ROW_COUNT;

  -- Encomendas abandonadas do mesmo SKU deixam de bloquear sessão Stripe.
  UPDATE public.orders o
  SET status = 'cancelado',
      expiry_reason = coalesce(nullif(trim(o.expiry_reason), ''), 'superseded_by_new_checkout'),
      stripe_checkout_session_id = CASE
        WHEN coalesce(o.amount_paid_cents, 0) = 0 THEN NULL
        ELSE o.stripe_checkout_session_id
      END
  WHERE o.product_id = p_product_id
    AND lower(trim(coalesce(o.status, ''))) = 'reserva_pendente'
    AND coalesce(o.amount_paid_cents, 0) = 0
    AND o.stripe_refund_id IS NULL
    AND (p_keep_attempt_id IS NULL OR o.checkout_attempt_id IS DISTINCT FROM p_keep_attempt_id)
    AND (
      (p_buyer_id IS NOT NULL AND o.buyer_id = p_buyer_id)
      OR (p_guest_session_id IS NOT NULL AND o.guest_session_id = p_guest_session_id)
    );

  RETURN v_n;
END;
$$;

REVOKE ALL ON FUNCTION public.batata_commerce_release_buyer_product_active_holds(uuid, uuid, uuid, uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.batata_commerce_release_buyer_product_active_holds(uuid, uuid, uuid, uuid)
  TO service_role;

CREATE OR REPLACE FUNCTION public.trg_batata_holds_supersede_buyer_product()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  IF NEW.status = 'active'
     AND NEW.released_at IS NULL
     AND NEW.product_id IS NOT NULL THEN
    PERFORM public.batata_commerce_release_buyer_product_active_holds(
      NEW.buyer_id,
      NEW.guest_session_id,
      NEW.product_id,
      NEW.attempt_id
    );
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_batata_holds_supersede_buyer_product
  ON public.commerce_checkout_holds;
CREATE TRIGGER trg_batata_holds_supersede_buyer_product
  BEFORE INSERT ON public.commerce_checkout_holds
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_batata_holds_supersede_buyer_product();

CREATE OR REPLACE FUNCTION public.trg_batata_release_holds_on_order_cancel()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  IF NEW.checkout_attempt_id IS NOT NULL
     AND lower(trim(coalesce(NEW.status, ''))) IN (
       'cancelado', 'cancelled', 'expired', 'cancelado_reembolsado'
     )
     AND lower(trim(coalesce(OLD.status, ''))) IS DISTINCT FROM
         lower(trim(coalesce(NEW.status, ''))) THEN
    UPDATE public.commerce_checkout_holds h
    SET status = 'released',
        released_at = timezone('utc', now())
    WHERE h.attempt_id = NEW.checkout_attempt_id
      AND h.status = 'active'
      AND h.released_at IS NULL;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_batata_release_holds_on_order_cancel ON public.orders;
CREATE TRIGGER trg_batata_release_holds_on_order_cancel
  AFTER UPDATE OF status ON public.orders
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_batata_release_holds_on_order_cancel();
