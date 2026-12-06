-- DE-312-20 / RT-A1-2973-DISPUTE-INGEST-LINKAGE
-- Problem: batata_apply_stripe_dispute_freeze UPDATE path never set order_id/seller_id,
-- so a first ingest with null linkage stayed null forever (one-shot 298 heal only).
-- Fix: coalesce order_id/seller_id/PI/charge on UPDATE; if still null, resolve from
-- orders.stripe_payment_intent_id (same as 298 heal). Soft — no Stripe LIVE.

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
  v_order_id uuid := p_order_id;
  v_seller_id uuid := p_seller_id;
  v_pi text := nullif(trim(coalesce(p_payment_intent_id, '')), '');
  v_healed_order uuid;
  v_healed_seller uuid;
BEGIN
  IF p_stripe_dispute_id IS NULL OR length(trim(p_stripe_dispute_id)) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_dispute_id');
  END IF;
  IF p_amount_cents IS NULL OR p_amount_cents < 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid_amount');
  END IF;

  v_eur := round(p_amount_cents::numeric / 100.0, 2);

  -- DE-312-20: resolve order from PI when caller could not link.
  IF v_order_id IS NULL AND v_pi IS NOT NULL THEN
    SELECT o.id, o.seller_id
      INTO v_healed_order, v_healed_seller
    FROM public.orders o
    WHERE o.stripe_payment_intent_id = v_pi
    ORDER BY o.created_at ASC
    LIMIT 1;
    IF v_healed_order IS NOT NULL THEN
      v_order_id := v_healed_order;
      v_seller_id := coalesce(v_seller_id, v_healed_seller);
    END IF;
  END IF;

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
    -- Heal null linkage on UPDATE (prior gap left first-null sticky).
    UPDATE public.stripe_disputes
    SET status = coalesce(p_status, status),
        reason = coalesce(p_reason, reason),
        amount_cents = p_amount_cents,
        evidence_due_by = coalesce(p_evidence_due_by, evidence_due_by),
        stripe_event_id = coalesce(p_stripe_event_id, stripe_event_id),
        raw_summary = coalesce(p_raw, raw_summary),
        order_id = coalesce(order_id, v_order_id),
        seller_id = coalesce(seller_id, v_seller_id),
        payment_intent_id = coalesce(nullif(trim(coalesce(payment_intent_id, '')), ''), v_pi),
        charge_id = coalesce(nullif(trim(coalesce(charge_id, '')), ''), nullif(trim(coalesce(p_charge_id, '')), '')),
        updated_at = now()
    WHERE id = v_row.id
    RETURNING * INTO v_row;
    v_order_id := coalesce(v_row.order_id, v_order_id);
    v_seller_id := coalesce(v_row.seller_id, v_seller_id);
  ELSE
    INSERT INTO public.stripe_disputes (
      stripe_dispute_id, charge_id, payment_intent_id, order_id, seller_id,
      amount_cents, status, reason, evidence_due_by, stripe_event_id, raw_summary
    ) VALUES (
      trim(p_stripe_dispute_id), p_charge_id, p_payment_intent_id, v_order_id,
      v_seller_id, p_amount_cents, coalesce(p_status, 'needs_response'),
      p_reason, p_evidence_due_by, p_stripe_event_id, coalesce(p_raw, '{}'::jsonb)
    )
    RETURNING * INTO v_row;
  END IF;

  v_freeze := greatest(v_eur - v_already, 0);

  IF v_seller_id IS NOT NULL AND v_freeze > 0 THEN
    PERFORM public.batata_ensure_wallet(v_seller_id);
    SELECT balance, coalesce(held_balance, 0)
      INTO v_bal, v_held
    FROM public.wallets WHERE id = v_seller_id FOR UPDATE;

    IF v_bal - v_held >= v_freeze THEN
      UPDATE public.wallets
      SET held_balance = coalesce(held_balance, 0) + v_freeze,
          updated_at = now()
      WHERE id = v_seller_id;
    ELSE
      v_debt := v_freeze - greatest(v_bal - v_held, 0);
      UPDATE public.wallets
      SET held_balance = coalesce(held_balance, 0) + greatest(v_bal - v_held, 0),
          recovery_debt = coalesce(recovery_debt, 0) + v_debt,
          updated_at = now()
      WHERE id = v_seller_id;
      v_freeze := greatest(v_bal - v_held, 0);
    END IF;

    UPDATE public.stripe_disputes
    SET frozen_eur = coalesce(frozen_eur, 0) + v_freeze,
        recovery_eur = coalesce(recovery_eur, 0) + v_debt,
        updated_at = now()
    WHERE id = v_row.id;

    INSERT INTO public.wallet_transactions (wallet_id, amount, type, description)
    VALUES (
      v_seller_id, 0, 'hold_dispute',
      'Retenção disputa Stripe ' || trim(p_stripe_dispute_id) ||
      ' (+' || v_freeze::text || '€ held)'
    );
  END IF;

  IF v_order_id IS NOT NULL THEN
    PERFORM set_config('batata.allow_internal_order_cols', '1', true);
    UPDATE public.orders
    SET stripe_dispute_id = trim(p_stripe_dispute_id),
        stripe_dispute_amount_cents = p_amount_cents,
        stripe_dispute_status = coalesce(p_status, stripe_dispute_status),
        funds_hold_until = greatest(
          coalesce(funds_hold_until, now()),
          now() + interval '30 days'
        )
    WHERE id = v_order_id;

    BEGIN
      v_prev := public.batata_ship_clock_pause(v_order_id);
    EXCEPTION WHEN OTHERS THEN
      v_prev := jsonb_build_object('ok', false, 'error', SQLERRM);
    END;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'dispute_id', v_row.id,
    'order_id', v_order_id,
    'seller_id', v_seller_id,
    'frozen_eur', v_freeze,
    'recovery_eur', v_debt,
    'ship_clock', coalesce(v_prev, '{}'::jsonb)
  );
END;
$function$;

-- Safety net: heal any still-null rows that already have a PI match (idempotent).
UPDATE public.stripe_disputes d
SET order_id = o.id,
    seller_id = coalesce(d.seller_id, o.seller_id),
    updated_at = now()
FROM public.orders o
WHERE d.order_id IS NULL
  AND d.payment_intent_id IS NOT NULL
  AND length(trim(d.payment_intent_id)) > 3
  AND o.stripe_payment_intent_id = d.payment_intent_id;

NOTIFY pgrst, 'reload schema';
