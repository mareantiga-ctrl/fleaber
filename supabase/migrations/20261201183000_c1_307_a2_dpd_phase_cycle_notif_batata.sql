-- C1-307 A2: DPD intermediate phases + commercial-cycle notifications
-- Additive only. No financial column rewrites. DPD comercial remains OFF
-- (phases filled by QA tracking sync / seller mark shipped).
-- Preserves 300.1 reservation policy (untouched).

-- ---------------------------------------------------------------------------
-- Columns: granular DPD phase without expanding orders.status CHECK
-- ---------------------------------------------------------------------------
ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS dpd_phase text,
  ADD COLUMN IF NOT EXISTS dpd_transit_at timestamptz,
  ADD COLUMN IF NOT EXISTS dpd_pickup_at timestamptz;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'orders_dpd_phase_chk'
  ) THEN
    ALTER TABLE public.orders
      ADD CONSTRAINT orders_dpd_phase_chk
      CHECK (
        dpd_phase IS NULL
        OR lower(dpd_phase) IN (
          'labeled', 'accept', 'transit', 'pickup', 'delivered'
        )
      );
  END IF;
END $$;

COMMENT ON COLUMN public.orders.dpd_phase IS
  'C1-307 A2: labeled|accept|transit|pickup|delivered — UI phases while status may stay enviado until delivered.';

-- ---------------------------------------------------------------------------
-- Allowlist previews for phase chat cards
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.batata_chat_client_notes_allowed(p_text text)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
AS $function$
  SELECT
    length(trim(coalesce(p_text, ''))) = 0
    OR lower(trim(p_text)) IN (
      'stripe_paid_direct',
      'ok',
      'paguei',
      'pago',
      'comprovativo',
      'comprovativo anexo',
      'obrigado',
      'ja enviei',
      'já enviei',
      'segue o comprovativo anexo por favor',
      'pedido de cancelamento',
      'cancelamento aceite',
      'cancelamento recusado',
      'nova mensagem',
      'mensagem',
      'proposta',
      'nova proposta',
      'reserva',
      'encomenda',
      'encomenda enviada',
      'encomenda concluída',
      'encomenda concluida',
      'artigo enviado',
      'em trânsito',
      'em transito',
      'disponível no ponto',
      'disponivel no ponto',
      'aceitação dpd',
      'aceitacao dpd',
      'foto',
      'imagem'
    );
$function$;

-- ---------------------------------------------------------------------------
-- Notifications when dpd_phase advances (no new JSON chat kinds —
-- batata_chat_messages_assert_json_card deny-list would block dpd_* cards).
-- UI phase copy comes from orders.dpd_phase (Encomendas / chat banner).
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.batata_orders_notify_dpd_phase()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_new text := lower(trim(coalesce(NEW.dpd_phase, '')));
  v_old text := lower(trim(coalesce(OLD.dpd_phase, '')));
  v_kind text;
  v_title text;
  v_body text;
BEGIN
  IF TG_OP <> 'UPDATE' THEN
    RETURN NEW;
  END IF;
  IF v_new = '' OR v_new = v_old THEN
    RETURN NEW;
  END IF;

  IF v_new = 'accept' THEN
    v_kind := 'dpd_accepted';
    v_title := 'A transportadora aceitou a encomenda';
    v_body := 'A tua encomenda foi aceite no ponto / hub DPD.';
  ELSIF v_new = 'transit' THEN
    v_kind := 'dpd_in_transit';
    v_title := 'Encomenda em trânsito';
    v_body := 'A tua encomenda está a caminho.';
  ELSIF v_new = 'pickup' THEN
    v_kind := 'dpd_at_pickup';
    v_title := 'Encomenda disponível no ponto';
    v_body := 'Já podes levantar a encomenda no ponto de entrega.';
  ELSE
    -- labeled/delivered: shipped/entregue notifs cover those milestones.
    RETURN NEW;
  END IF;

  IF NEW.buyer_id IS NULL THEN
    RETURN NEW;
  END IF;

  BEGIN
    PERFORM public.batata_emit_user_notification_trusted(
      NEW.buyer_id,
      v_kind,
      v_title,
      v_body,
      null,
      NEW.product_id,
      null,
      NEW.seller_id,
      'dpd_phase:' || NEW.id::text || ':' || v_new
    );
  EXCEPTION WHEN others THEN
    NULL;
  END;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_batata_orders_ensure_dpd_phase_chat_card ON public.orders;
DROP TRIGGER IF EXISTS trg_batata_orders_notify_dpd_phase ON public.orders;
CREATE TRIGGER trg_batata_orders_notify_dpd_phase
  AFTER UPDATE OF dpd_phase ON public.orders
  FOR EACH ROW
  EXECUTE FUNCTION public.batata_orders_notify_dpd_phase();

COMMENT ON FUNCTION public.batata_orders_notify_dpd_phase() IS
  'C1-307 A2: buyer notifs on dpd_phase accept/transit/pickup (no new chat JSON kinds).';
-- ---------------------------------------------------------------------------
-- Notify on status → enviado / entregue (commercial cycle)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.batata_orders_notify_shipping_cycle()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_new text := lower(trim(coalesce(NEW.status, '')));
  v_old text := lower(trim(coalesce(OLD.status, '')));
BEGIN
  IF TG_OP <> 'UPDATE' THEN
    RETURN NEW;
  END IF;
  IF v_new = v_old THEN
    RETURN NEW;
  END IF;

  BEGIN
    IF v_new = 'enviado' AND v_old IN ('pago', 'premio_rifa', 'reservado', 'reserva_pendente') THEN
      IF NEW.buyer_id IS NOT NULL THEN
        PERFORM public.batata_emit_user_notification_trusted(
          NEW.buyer_id,
          'reservation_order_shipped',
          'Encomenda enviada',
          'O vendedor marcou a encomenda como enviada.',
          null,
          NEW.product_id,
          null,
          NEW.seller_id,
          'order_shipped:' || NEW.id::text || ':buyer'
        );
      END IF;
      -- Stamp labeled/accept phase if DPD label already exists and phase empty
      IF NEW.dpd_phase IS NULL AND (
           coalesce(NEW.dpd_tracking_code, '') <> ''
           OR coalesce(NEW.dpd_label_url, '') <> ''
         ) THEN
        NEW.dpd_phase := 'labeled';
      END IF;
    END IF;

    IF v_new = 'entregue' AND v_old IN ('enviado', 'pago') THEN
      IF NEW.buyer_id IS NOT NULL THEN
        PERFORM public.batata_emit_user_notification_trusted(
          NEW.buyer_id,
          'reservation_order_completed',
          'Encomenda entregue',
          'Confirma a receção e deixa avaliação quando estiveres pronto.',
          null,
          NEW.product_id,
          null,
          NEW.seller_id,
          'order_delivered:' || NEW.id::text || ':buyer'
        );
      END IF;
      IF NEW.dpd_phase IS DISTINCT FROM 'delivered' THEN
        NEW.dpd_phase := 'delivered';
      END IF;
      IF NEW.dpd_delivered_at IS NULL THEN
        NEW.dpd_delivered_at := timezone('utc', now());
      END IF;
    END IF;
  EXCEPTION WHEN others THEN
    NULL;
  END;

  RETURN NEW;
END;
$$;

-- BEFORE so we can stamp dpd_phase on NEW for entregue/enviado
DROP TRIGGER IF EXISTS trg_batata_orders_notify_shipping_cycle ON public.orders;
CREATE TRIGGER trg_batata_orders_notify_shipping_cycle
  BEFORE UPDATE OF status ON public.orders
  FOR EACH ROW
  EXECUTE FUNCTION public.batata_orders_notify_shipping_cycle();

COMMENT ON FUNCTION public.batata_orders_notify_shipping_cycle() IS
  'C1-307 A2: buyer notifs on enviado/entregue + stamp dpd_phase when applicable.';

-- When label URL/tracking first set → phase labeled (no status change)
CREATE OR REPLACE FUNCTION public.batata_orders_stamp_dpd_labeled()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF TG_OP <> 'UPDATE' THEN
    RETURN NEW;
  END IF;
  IF NEW.dpd_phase IS NOT NULL THEN
    RETURN NEW;
  END IF;
  IF (
       (coalesce(NEW.dpd_tracking_code, '') <> '' AND coalesce(OLD.dpd_tracking_code, '') = '')
    OR (coalesce(NEW.dpd_label_url, '') <> '' AND coalesce(OLD.dpd_label_url, '') = '')
    OR (NEW.dpd_created_at IS NOT NULL AND OLD.dpd_created_at IS NULL)
  ) THEN
    NEW.dpd_phase := 'labeled';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_batata_orders_stamp_dpd_labeled ON public.orders;
CREATE TRIGGER trg_batata_orders_stamp_dpd_labeled
  BEFORE UPDATE OF dpd_tracking_code, dpd_label_url, dpd_created_at ON public.orders
  FOR EACH ROW
  EXECUTE FUNCTION public.batata_orders_stamp_dpd_labeled();

NOTIFY pgrst, 'reload schema';
