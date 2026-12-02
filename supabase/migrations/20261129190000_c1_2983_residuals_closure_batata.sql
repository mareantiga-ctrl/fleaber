-- C1-298.3 — fecho residual: notifs, bundle cron, amazon watchdog cron,
-- condition canonicalize, ship_by_at readiness (flags OFF).
-- BATATA: não activar DPD / ship_by_at / Stripe LIVE.

-- ---------------------------------------------------------------------------
-- F-A4-297-012 — retract notifs when payment no longer pending + GC orphans
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.batata_orders_retract_reservation_notifs()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  new_st text := lower(trim(coalesce(NEW.status, '')));
BEGIN
  -- Retirar CTA «aguardar pagamento» assim que a encomenda deixa de ser
  -- pagável (pago / cancelado / expirado / confirmação / envio / concluído).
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
    'aguarda_confirmacao',
    'enviado',
    'entregue',
    'concluido',
    'completed',
    'premio_rifa'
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

COMMENT ON FUNCTION public.batata_orders_retract_reservation_notifs() IS
  'C1-298.3: delete reservation_* notifs when order leaves unpaid-pending.';

-- Só emitir «aguardar pagamento» em estados realmente pagáveis.
CREATE OR REPLACE FUNCTION public.batata_orders_notify_reservation_created()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_status text := lower(trim(coalesce(NEW.status, '')));
  v_old text;
  v_should boolean := false;
BEGIN
  IF tg_op = 'INSERT' THEN
    v_should := v_status IN (
      'reserva_pendente', 'pendente', 'aguarda_pagamento', 'reservado'
    );
  ELSIF tg_op = 'UPDATE' THEN
    v_old := lower(trim(coalesce(OLD.status, '')));
    v_should := v_status IN (
      'reserva_pendente', 'pendente', 'aguarda_pagamento', 'reservado'
    ) AND v_old IS DISTINCT FROM v_status
      AND v_old NOT IN (
        'reserva_pendente', 'pendente', 'aguarda_pagamento', 'reservado'
      );
  ELSE
    RETURN NEW;
  END IF;

  IF NOT v_should THEN
    RETURN NEW;
  END IF;

  IF NEW.buyer_id IS NOT NULL THEN
    PERFORM public.batata_emit_user_notification_trusted(
      NEW.buyer_id,
      'reservation_pending_buyer',
      'Reserva a aguardar pagamento',
      'Tens uma encomenda pendente. Abre Encomendas e Compras para pagar ou cancelar.',
      NULL,
      NEW.product_id,
      NULL,
      NEW.seller_id,
      'reservation_buyer:' || NEW.id::text
    );
  END IF;

  IF NEW.seller_id IS NOT NULL THEN
    PERFORM public.batata_emit_user_notification_trusted(
      NEW.seller_id,
      'reservation_pending_seller',
      'Nova reserva pendente',
      'Um comprador reservou um artigo. O pagamento ainda não foi confirmado.',
      NULL,
      NEW.product_id,
      NULL,
      NEW.buyer_id,
      'reservation_seller:' || NEW.id::text
    );
  END IF;

  RETURN NEW;
END;
$function$;

COMMENT ON FUNCTION public.batata_orders_notify_reservation_created() IS
  'C1-298.3: notify only unpaid-pending statuses (not aguarda_confirmacao).';

-- GC: orphans (order missing) + stale vs non-payable status
CREATE OR REPLACE FUNCTION public.batata_gc_stale_reservation_notifs()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_orphan int := 0;
  v_stale int := 0;
BEGIN
  WITH doomed AS (
    SELECT n.id
    FROM public.user_notifications n
    LEFT JOIN public.orders o
      ON o.id::text = substring(
        n.dedupe_key FROM 'reservation_(?:buyer|seller):([0-9a-f-]{36})'
      )
    WHERE n.dedupe_key LIKE 'reservation_%'
      AND o.id IS NULL
  )
  DELETE FROM public.user_notifications n
  USING doomed d
  WHERE n.id = d.id;
  GET DIAGNOSTICS v_orphan = ROW_COUNT;

  WITH doomed AS (
    SELECT n.id
    FROM public.user_notifications n
    JOIN public.orders o
      ON o.id::text = substring(
        n.dedupe_key FROM 'reservation_(?:buyer|seller):([0-9a-f-]{36})'
      )
    WHERE n.dedupe_key LIKE 'reservation_%'
      AND lower(trim(coalesce(o.status, ''))) NOT IN (
        'reserva_pendente', 'pendente', 'aguarda_pagamento', 'reservado'
      )
  )
  DELETE FROM public.user_notifications n
  USING doomed d
  WHERE n.id = d.id;
  GET DIAGNOSTICS v_stale = ROW_COUNT;

  RETURN jsonb_build_object(
    'ok', true,
    'orphan_deleted', v_orphan,
    'stale_deleted', v_stale
  );
END;
$$;

REVOKE ALL ON FUNCTION public.batata_gc_stale_reservation_notifs() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.batata_gc_stale_reservation_notifs() TO service_role;

DO $$
BEGIN
  PERFORM public.batata_gc_stale_reservation_notifs();
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'gc reservation notifs: %', SQLERRM;
END $$;

-- ---------------------------------------------------------------------------
-- F-A4-297-002 — cron automático para batata_bundle_touch_expiry
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.batata_bundle_touch_expiry_cron()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  RETURN public.batata_bundle_touch_expiry(NULL);
END;
$$;

REVOKE ALL ON FUNCTION public.batata_bundle_touch_expiry_cron()
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.batata_bundle_touch_expiry_cron() TO service_role;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'batata_bundle_touch_expiry') THEN
    PERFORM cron.unschedule('batata_bundle_touch_expiry');
  END IF;
  PERFORM cron.schedule(
    'batata_bundle_touch_expiry',
    '*/10 * * * *',
    $cron$select public.batata_bundle_touch_expiry_cron();$cron$
  );
EXCEPTION WHEN undefined_table THEN
  RAISE NOTICE 'cron.job missing — bundle expiry schedule skipped';
WHEN OTHERS THEN
  RAISE NOTICE 'bundle cron schedule: %', SQLERRM;
END $$;

COMMENT ON FUNCTION public.batata_bundle_touch_expiry(uuid) IS
  'C1-298.3: expira pending/awaiting_payment; cron */10 via batata_bundle_touch_expiry_cron.';

-- Heal now (idempotent)
DO $$
BEGIN
  PERFORM public.batata_bundle_touch_expiry(NULL);
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'bundle_touch_expiry heal: %', SQLERRM;
END $$;

-- ---------------------------------------------------------------------------
-- F-A4-2973-001 — Amazon stuck: recurring watchdog (root cause: client-driven
-- import abandoned mid-flight / ZIP178 prep publish=false left status=importing)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.batata_amazon_import_watchdog()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_n int := 0;
BEGIN
  UPDATE public.amazon_import_lots
  SET
    status = 'failed',
    last_error = coalesce(
      nullif(trim(last_error), ''),
      'C1-298.3 watchdog: stuck importing >2h (client import abandoned or no progress)'
    ),
    updated_at = timezone('utc', now())
  WHERE lower(trim(coalesce(status, ''))) = 'importing'
    AND coalesce(updated_at, created_at) < timezone('utc', now()) - interval '2 hours';
  GET DIAGNOSTICS v_n = ROW_COUNT;

  RETURN jsonb_build_object('ok', true, 'failed_stuck', v_n);
END;
$$;

REVOKE ALL ON FUNCTION public.batata_amazon_import_watchdog()
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.batata_amazon_import_watchdog() TO service_role;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'batata_amazon_import_watchdog') THEN
    PERFORM cron.unschedule('batata_amazon_import_watchdog');
  END IF;
  PERFORM cron.schedule(
    'batata_amazon_import_watchdog',
    '15 * * * *',
    $cron$select public.batata_amazon_import_watchdog();$cron$
  );
EXCEPTION WHEN undefined_table THEN
  RAISE NOTICE 'cron.job missing — amazon watchdog schedule skipped';
WHEN OTHERS THEN
  RAISE NOTICE 'amazon cron schedule: %', SQLERRM;
END $$;

DO $$
BEGIN
  PERFORM public.batata_amazon_import_watchdog();
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'amazon watchdog heal: %', SQLERRM;
END $$;

-- ---------------------------------------------------------------------------
-- F-A4-2973-002 — canonicalize products.state (physical condition vocab)
-- Canonical: Novo | Muito bom | Bom | Satisfatório | Com Defeito
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.batata_canonicalize_product_state(p_raw text)
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
  v text := lower(trim(coalesce(p_raw, '')));
BEGIN
  IF v = '' THEN
    RETURN NULL;
  END IF;
  IF v IN ('novo', 'new') THEN
    RETURN 'Novo';
  END IF;
  IF v IN ('muito bom', 'como novo', 'como-novo', 'mint', 'like new', 'like-new') THEN
    RETURN 'Muito bom';
  END IF;
  IF v IN ('bom', 'bom estado', 'good', 'good condition') THEN
    RETURN 'Bom';
  END IF;
  IF v IN ('satisfatório', 'satisfatorio', 'usado', 'used', 'aceitável', 'aceitavel', 'fair') THEN
    RETURN 'Satisfatório';
  END IF;
  IF v IN ('com defeito', 'defeito', 'damaged', 'defect', 'for parts') THEN
    RETURN 'Com Defeito';
  END IF;
  -- already canonical (preserve casing of known labels)
  IF p_raw IN ('Novo', 'Muito bom', 'Bom', 'Satisfatório', 'Com Defeito') THEN
    RETURN p_raw;
  END IF;
  RETURN p_raw; -- unknown: leave for ops review
END;
$$;

CREATE OR REPLACE FUNCTION public.batata_products_canonicalize_state_trg()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  NEW.state := public.batata_canonicalize_product_state(NEW.state);
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_batata_products_canonicalize_state ON public.products;
CREATE TRIGGER trg_batata_products_canonicalize_state
  BEFORE INSERT OR UPDATE OF state ON public.products
  FOR EACH ROW
  EXECUTE FUNCTION public.batata_products_canonicalize_state_trg();

UPDATE public.products
SET state = public.batata_canonicalize_product_state(state)
WHERE state IS NOT NULL
  AND state IS DISTINCT FROM public.batata_canonicalize_product_state(state);

REVOKE ALL ON FUNCTION public.batata_canonicalize_product_state(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.batata_canonicalize_product_state(text)
  TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- ship_by_at readiness — schedule expire fn (no-op while flags OFF)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.batata_expire_shipping_deadlines_cron()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  -- Safe while flags OFF: function returns skipped=true.
  RETURN public.batata_expire_shipping_deltas_and_deadlines(
    timezone('utc', now()),
    40
  );
END;
$$;

REVOKE ALL ON FUNCTION public.batata_expire_shipping_deadlines_cron()
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.batata_expire_shipping_deadlines_cron() TO service_role;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'batata_expire_shipping_deadlines') THEN
    PERFORM cron.unschedule('batata_expire_shipping_deadlines');
  END IF;
  PERFORM cron.schedule(
    'batata_expire_shipping_deadlines',
    '*/15 * * * *',
    $cron$select public.batata_expire_shipping_deadlines_cron();$cron$
  );
EXCEPTION WHEN undefined_table THEN
  RAISE NOTICE 'cron.job missing — ship deadline schedule skipped';
WHEN OTHERS THEN
  RAISE NOTICE 'ship deadline cron: %', SQLERRM;
END $$;

-- Ensure commercial flags remain OFF (idempotent)
UPDATE public.fleaber_feature_flags
SET enabled = false
WHERE key IN (
  'order_ship_deadline_enabled',
  'order_ship_deadline_autocancel_enabled',
  'dpd_create_enabled'
)
AND enabled IS DISTINCT FROM false;

NOTIFY pgrst, 'reload schema';
