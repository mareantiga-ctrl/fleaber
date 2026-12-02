-- C1-307 A1 — dispute evidence persist + fresh cancel notifications
-- F-A2-303-DISPUTE-PERSIST / F-A2-3011-005
-- F-A3-303-CANCEL-NOTIF-MISSING
-- NO-GO comercial. Stripe TEST only. Sem force financeiro em massa.

-- ---------------------------------------------------------------------------
-- F-A2-303-DISPUTE-PERSIST
-- Edge submit-dispute-evidence (service_role) inserts into
-- stripe_dispute_evidence_uploads; 303 A2 saw persist_failed for missing grants.
-- stripe_disputes grants already present (302). Do not weaken RLS.
-- ---------------------------------------------------------------------------
DO $$
BEGIN
  IF to_regclass('public.stripe_dispute_evidence_uploads') IS NOT NULL THEN
    GRANT SELECT, INSERT, UPDATE ON public.stripe_dispute_evidence_uploads TO service_role;
  END IF;
END
$$;

-- ---------------------------------------------------------------------------
-- F-A3-303-CANCEL-NOTIF-MISSING
-- Cancel previously only retracted pending-payment notifs (268). Owner saw
-- no fresh «Reserva cancelada» after a successful cancel. Emit trusted
-- cancel notifs with distinct dedupe keys (idempotent).
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.batata_orders_retract_reservation_notifs()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  new_st text := lower(trim(coalesce(NEW.status, '')));
  v_is_live boolean := false;
  v_buyer_title text;
  v_buyer_body text;
  v_seller_title text;
  v_seller_body text;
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

  -- Retract unpaid-pending alerts for this order.
  DELETE FROM public.user_notifications
  WHERE dedupe_key IN (
    'reservation_buyer:' || NEW.id::text,
    'reservation_seller:' || NEW.id::text
  );

  -- Fresh cancel notifications (only on cancel/expire paths).
  IF new_st IN (
    'cancelado', 'cancelled', 'canceled', 'expirado', 'expired',
    'cancelado_reembolsado'
  ) THEN
    v_is_live := (NEW.live_id IS NOT NULL OR NEW.live_item_id IS NOT NULL);
    IF v_is_live THEN
      v_buyer_title := 'Reserva cancelada';
      v_buyer_body := 'A tua reserva foi cancelada.';
      v_seller_title := 'Reserva cancelada';
      v_seller_body := 'Uma reserva foi cancelada.';
    ELSE
      v_buyer_title := 'Encomenda cancelada';
      v_buyer_body := 'A tua encomenda foi cancelada.';
      v_seller_title := 'Encomenda cancelada';
      v_seller_body := 'Uma encomenda foi cancelada.';
    END IF;

    IF NEW.buyer_id IS NOT NULL THEN
      PERFORM public.batata_emit_user_notification_trusted(
        NEW.buyer_id,
        'reservation_cancelled_buyer',
        v_buyer_title,
        v_buyer_body,
        NULL,
        NEW.product_id,
        NULL,
        NEW.seller_id,
        'reservation_cancelled_buyer:' || NEW.id::text
      );
    END IF;

    IF NEW.seller_id IS NOT NULL THEN
      PERFORM public.batata_emit_user_notification_trusted(
        NEW.seller_id,
        'reservation_cancelled_seller',
        v_seller_title,
        v_seller_body,
        NULL,
        NEW.product_id,
        NULL,
        NEW.buyer_id,
        'reservation_cancelled_seller:' || NEW.id::text
      );
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

COMMENT ON FUNCTION public.batata_orders_retract_reservation_notifs() IS
  'ZIP268+C1-307: retract pending notifs on leave-pending; emit fresh cancel notifs.';
