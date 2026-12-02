-- C1-298.3.1 — follow-up gaps from subagent probes (flags ship/DPD remain OFF).
-- F-A4-297-012 copy live vs mão; G6 resume GUC; G5 dispute↔ship clock; bundle_quote_ready GC.

-- ---------------------------------------------------------------------------
-- F-A4-297-012 — copy: «Reserva» só live; mão/marketplace = «Encomenda»
-- ---------------------------------------------------------------------------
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
  v_is_live boolean := false;
  v_buyer_title text;
  v_buyer_body text;
  v_seller_title text;
  v_seller_body text;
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

  v_is_live := (NEW.live_id IS NOT NULL OR NEW.live_item_id IS NOT NULL);

  IF v_is_live THEN
    v_buyer_title := 'Reserva a aguardar pagamento';
    v_buyer_body :=
      'Tens uma encomenda pendente. Abre Encomendas e Compras para pagar ou cancelar.';
    v_seller_title := 'Nova reserva pendente';
    v_seller_body :=
      'Um comprador reservou um artigo. O pagamento ainda não foi confirmado.';
  ELSE
    v_buyer_title := 'Encomenda a aguardar pagamento';
    v_buyer_body :=
      'Tens uma encomenda pendente. Abre Encomendas e Compras para pagar ou cancelar.';
    v_seller_title := 'Nova encomenda pendente';
    v_seller_body :=
      'Um comprador tem uma encomenda por pagar. O pagamento ainda não foi confirmado.';
  END IF;

  IF NEW.buyer_id IS NOT NULL THEN
    PERFORM public.batata_emit_user_notification_trusted(
      NEW.buyer_id,
      'reservation_pending_buyer',
      v_buyer_title,
      v_buyer_body,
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
      v_seller_title,
      v_seller_body,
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
  'C1-298.3.1: unpaid-pending only; live=Reserva copy; mão/mkt=Encomenda copy.';

-- ---------------------------------------------------------------------------
-- G6 — batata_ship_clock_resume: GUC no ramo unpause
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.batata_ship_clock_resume(p_order_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_order public.orders%rowtype;
  v_rem integer;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;
  IF v_order.ship_clock_paused_at IS NULL THEN
    IF v_order.ship_by_at IS NULL
       AND public.batata_flag_enabled('order_ship_deadline_enabled') THEN
      PERFORM set_config('batata.allow_internal_order_cols', '1', true);
      UPDATE public.orders SET
        ship_by_at = public.batata_add_business_days(now(), 5)
      WHERE id = p_order_id;
      RETURN jsonb_build_object('ok', true, 'started', true);
    END IF;
    RETURN jsonb_build_object('ok', true, 'paused', false);
  END IF;
  v_rem := coalesce(v_order.ship_deadline_paused_remaining_seconds, 0);
  PERFORM set_config('batata.allow_internal_order_cols', '1', true);
  UPDATE public.orders SET
    ship_by_at = now() + make_interval(secs => v_rem),
    ship_clock_paused_at = null,
    ship_deadline_paused_remaining_seconds = null
  WHERE id = p_order_id;
  RETURN jsonb_build_object(
    'ok', true,
    'resumed', true,
    'ship_by_at', now() + make_interval(secs => v_rem)
  );
END;
$function$;

-- ---------------------------------------------------------------------------
-- G5 — disputa Stripe pausa/retoma o relógio de envio
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.batata_apply_stripe_dispute_freeze(
  p_stripe_dispute_id text,
  p_order_id uuid,
  p_seller_id uuid,
  p_amount_cents integer,
  p_status text,
  p_reason text,
  p_charge_id text,
  p_payment_intent_id text,
  p_stripe_event_id text,
  p_evidence_due_by timestamp with time zone,
  p_raw jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_eur numeric(12, 2);
  v_row public.stripe_disputes%rowtype;
  v_bal numeric(12, 2);
  v_held numeric(12, 2);
  v_freeze numeric(12, 2);
  v_debt numeric(12, 2) := 0;
  v_already numeric(12, 2) := 0;
  v_prev jsonb;
BEGIN
  -- Reuse prior body via call pattern: keep freeze logic, append ship pause.
  -- Inline copy of 120922 freeze (minimal delta: pause at end).
  IF p_stripe_dispute_id IS NULL OR length(trim(p_stripe_dispute_id)) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_dispute_id');
  END IF;
  IF p_amount_cents IS NULL OR p_amount_cents < 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_amount');
  END IF;

  v_eur := round(p_amount_cents::numeric / 100.0, 2);

  SELECT * INTO v_row
  FROM public.stripe_disputes
  WHERE stripe_dispute_id = trim(p_stripe_dispute_id)
  FOR UPDATE;

  IF FOUND THEN
    IF p_stripe_event_id IS NOT NULL
       AND v_row.stripe_event_id IS NOT DISTINCT FROM p_stripe_event_id THEN
      RETURN jsonb_build_object(
        'ok', true, 'idempotent', true, 'dispute_id', v_row.id
      );
    END IF;
    v_already := coalesce(v_row.frozen_eur, 0);
    UPDATE public.stripe_disputes
    SET status = coalesce(p_status, status),
        reason = coalesce(p_reason, reason),
        amount_cents = p_amount_cents,
        evidence_due_by = coalesce(p_evidence_due_by, evidence_due_by),
        stripe_event_id = coalesce(p_stripe_event_id, stripe_event_id),
        raw_summary = coalesce(p_raw, raw_summary),
        updated_at = now()
    WHERE id = v_row.id;
  ELSE
    INSERT INTO public.stripe_disputes (
      stripe_dispute_id, charge_id, payment_intent_id, order_id, seller_id,
      amount_cents, status, reason, evidence_due_by, stripe_event_id, raw_summary
    ) VALUES (
      trim(p_stripe_dispute_id), p_charge_id, p_payment_intent_id, p_order_id,
      p_seller_id, p_amount_cents, coalesce(p_status, 'needs_response'),
      p_reason, p_evidence_due_by, p_stripe_event_id, coalesce(p_raw, '{}'::jsonb)
    )
    RETURNING * INTO v_row;
  END IF;

  v_freeze := greatest(v_eur - v_already, 0);

  IF p_seller_id IS NOT NULL AND v_freeze > 0 THEN
    PERFORM public.batata_ensure_wallet(p_seller_id);
    SELECT balance, coalesce(held_balance, 0)
      INTO v_bal, v_held
    FROM public.wallets WHERE id = p_seller_id FOR UPDATE;

    IF v_bal - v_held >= v_freeze THEN
      UPDATE public.wallets
      SET held_balance = coalesce(held_balance, 0) + v_freeze,
          updated_at = now()
      WHERE id = p_seller_id;
    ELSE
      v_debt := v_freeze - greatest(v_bal - v_held, 0);
      UPDATE public.wallets
      SET held_balance = coalesce(held_balance, 0) + greatest(v_bal - v_held, 0),
          recovery_debt = coalesce(recovery_debt, 0) + v_debt,
          updated_at = now()
      WHERE id = p_seller_id;
      v_freeze := greatest(v_bal - v_held, 0);
    END IF;

    UPDATE public.stripe_disputes
    SET frozen_eur = coalesce(frozen_eur, 0) + v_freeze,
        recovery_eur = coalesce(recovery_eur, 0) + v_debt,
        updated_at = now()
    WHERE id = v_row.id;

    INSERT INTO public.wallet_transactions (wallet_id, amount, type, description)
    VALUES (
      p_seller_id, 0, 'hold_dispute',
      'Retenção disputa Stripe ' || trim(p_stripe_dispute_id) ||
      ' (+' || v_freeze::text || '€ held)'
    );
  END IF;

  IF p_order_id IS NOT NULL THEN
    PERFORM set_config('batata.allow_internal_order_cols', '1', true);
    UPDATE public.orders
    SET stripe_dispute_id = trim(p_stripe_dispute_id),
        stripe_dispute_amount_cents = p_amount_cents,
        stripe_dispute_status = coalesce(p_status, stripe_dispute_status),
        funds_hold_until = greatest(
          coalesce(funds_hold_until, now()),
          now() + interval '30 days'
        )
    WHERE id = p_order_id;

    -- G5: pausar prazo de envio enquanto disputa activa
    BEGIN
      v_prev := public.batata_ship_clock_pause(p_order_id);
    EXCEPTION WHEN OTHERS THEN
      v_prev := jsonb_build_object('ok', false, 'error', SQLERRM);
    END;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'dispute_id', v_row.id,
    'frozen_eur', v_freeze,
    'recovery_eur', v_debt,
    'ship_clock', coalesce(v_prev, '{}'::jsonb)
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.batata_release_stripe_dispute_freeze(
  p_stripe_dispute_id text,
  p_final_status text,
  p_stripe_event_id text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_row public.stripe_disputes%rowtype;
  v_unhold numeric(12, 2);
  v_clock jsonb := '{}'::jsonb;
BEGIN
  SELECT * INTO v_row
  FROM public.stripe_disputes
  WHERE stripe_dispute_id = trim(p_stripe_dispute_id)
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;

  IF p_stripe_event_id IS NOT NULL
     AND v_row.stripe_event_id IS NOT DISTINCT FROM p_stripe_event_id
     AND lower(coalesce(v_row.status, '')) = lower(coalesce(p_final_status, '')) THEN
    RETURN jsonb_build_object('ok', true, 'idempotent', true);
  END IF;

  v_unhold := coalesce(v_row.frozen_eur, 0);

  IF v_row.seller_id IS NOT NULL AND v_unhold > 0
     AND lower(coalesce(p_final_status, '')) IN ('won', 'warning_closed') THEN
    UPDATE public.wallets
    SET held_balance = greatest(coalesce(held_balance, 0) - v_unhold, 0),
        updated_at = now()
    WHERE id = v_row.seller_id;

    UPDATE public.stripe_disputes
    SET frozen_eur = 0, status = p_final_status,
        stripe_event_id = coalesce(p_stripe_event_id, stripe_event_id),
        updated_at = now()
    WHERE id = v_row.id;
  ELSIF lower(coalesce(p_final_status, '')) IN ('lost', 'charge_refunded') THEN
    UPDATE public.stripe_disputes
    SET status = p_final_status,
        stripe_event_id = coalesce(p_stripe_event_id, stripe_event_id),
        updated_at = now()
    WHERE id = v_row.id;
  ELSE
    UPDATE public.stripe_disputes
    SET status = coalesce(p_final_status, status),
        stripe_event_id = coalesce(p_stripe_event_id, stripe_event_id),
        updated_at = now()
    WHERE id = v_row.id;
  END IF;

  IF v_row.order_id IS NOT NULL THEN
    PERFORM set_config('batata.allow_internal_order_cols', '1', true);
    UPDATE public.orders
    SET stripe_dispute_status = coalesce(p_final_status, stripe_dispute_status)
    WHERE id = v_row.order_id;

    -- Retoma relógio só quando disputa fechada a favor do vendedor
    IF lower(coalesce(p_final_status, '')) IN ('won', 'warning_closed') THEN
      BEGIN
        v_clock := public.batata_ship_clock_resume(v_row.order_id);
      EXCEPTION WHEN OTHERS THEN
        v_clock := jsonb_build_object('ok', false, 'error', SQLERRM);
      END;
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'unheld_eur', v_unhold,
    'ship_clock', v_clock
  );
END;
$function$;

-- ---------------------------------------------------------------------------
-- Helper: notificar cancelamento por prazo (usado pelo Edge tick — G4)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.batata_notify_ship_deadline_cancelled(p_order_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_order public.orders%rowtype;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_found');
  END IF;

  IF v_order.buyer_id IS NOT NULL THEN
    PERFORM public.batata_emit_user_notification_trusted(
      v_order.buyer_id,
      'ship_deadline_auto_cancelled',
      'Encomenda cancelada — prazo de envio',
      'O prazo de envio expirou e a encomenda foi cancelada. O reembolso segue o fluxo Seguro Fleaber.',
      NULL,
      v_order.product_id,
      NULL,
      NULL,
      'ship_deadline_auto_cancelled:' || p_order_id::text
    );
  END IF;
  IF v_order.seller_id IS NOT NULL THEN
    PERFORM public.batata_emit_user_notification_trusted(
      v_order.seller_id,
      'ship_deadline_auto_cancelled',
      'Encomenda cancelada — prazo de envio',
      'O prazo de envio expirou sem envio. A encomenda foi cancelada automaticamente.',
      NULL,
      v_order.product_id,
      NULL,
      NULL,
      'ship_deadline_auto_cancelled_seller:' || p_order_id::text
    );
  END IF;

  RETURN jsonb_build_object('ok', true, 'order_id', p_order_id);
END;
$$;

REVOKE ALL ON FUNCTION public.batata_notify_ship_deadline_cancelled(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.batata_notify_ship_deadline_cancelled(uuid) TO service_role;

-- GC stale bundle_quote_ready when bundle already expired
DELETE FROM public.user_notifications n
WHERE n.dedupe_key LIKE 'bundle_quote_ready:%'
  AND EXISTS (
    SELECT 1 FROM public.product_bundles b
    WHERE b.id::text = substring(n.dedupe_key FROM 'bundle_quote_ready:([0-9a-f-]{36})')
      AND lower(b.status) IN ('expired', 'cancelled', 'canceled', 'purchased', 'paid')
  );

-- Keep commercial flags OFF
UPDATE public.fleaber_feature_flags
SET enabled = false
WHERE key IN (
  'order_ship_deadline_enabled',
  'order_ship_deadline_autocancel_enabled',
  'dpd_create_enabled'
)
AND enabled IS DISTINCT FROM false;

NOTIFY pgrst, 'reload schema';
