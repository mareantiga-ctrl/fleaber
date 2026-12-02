-- Mission 268 / D24-F003+F016 — retract reservation notifications when order
-- leaves pending-payment (cancel / expire / refund). Schema: user_notifications
-- has dedupe_key (reservation_buyer|seller:<order_id>), no payload/order_id.

CREATE OR REPLACE FUNCTION public.batata_orders_retract_reservation_notifs()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  new_st text := lower(trim(coalesce(NEW.status, '')));
BEGIN
  IF new_st NOT IN (
    'cancelado',
    'cancelled',
    'canceled',
    'expirado',
    'expired',
    'cancelado_reembolsado',
    'pago',
    'paid',
    'em_processamento',
    'enviado',
    'entregue',
    'concluido',
    'completed'
  ) THEN
    RETURN NEW;
  END IF;

  DELETE FROM public.user_notifications
  WHERE dedupe_key IN (
    'reservation_buyer:' || NEW.id::text,
    'reservation_seller:' || NEW.id::text
  );

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_batata_orders_retract_reservation_notifs ON public.orders;
CREATE TRIGGER trg_batata_orders_retract_reservation_notifs
  AFTER UPDATE OF status ON public.orders
  FOR EACH ROW
  WHEN (OLD.status IS DISTINCT FROM NEW.status)
  EXECUTE FUNCTION public.batata_orders_retract_reservation_notifs();

REVOKE ALL ON FUNCTION public.batata_orders_retract_reservation_notifs() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.batata_orders_retract_reservation_notifs() TO service_role;

COMMENT ON FUNCTION public.batata_orders_retract_reservation_notifs() IS
  'ZIP268: delete reservation_buyer/seller:<order_id> notifs when order leaves pending.';
