-- C1-304: abandon Stripe (Edge service_role) deve poder cancelar unpaid.
CREATE OR REPLACE FUNCTION public.batata_commerce_cancel_unpaid_order(
  p_order_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_row public.orders%ROWTYPE;
  v_st text;
  v_prior_cs text;
  v_service boolean := v_role IN ('service_role', 'supabase_admin');
BEGIN
  IF p_order_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'missing_order_id');
  END IF;

  IF v_uid IS NULL AND NOT v_service THEN
    RETURN jsonb_build_object('ok', false, 'error', 'auth_required');
  END IF;

  SELECT * INTO v_row FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'order_not_found');
  END IF;

  IF NOT v_service
     AND v_row.buyer_id IS DISTINCT FROM v_uid
     AND v_row.seller_id IS DISTINCT FROM v_uid THEN
    RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
  END IF;

  v_st := lower(trim(coalesce(v_row.status, '')));
  IF v_st IN (
    'cancelado', 'cancelada', 'cancelled', 'canceled', 'cancelado_reembolsado'
  ) THEN
    RETURN jsonb_build_object(
      'ok', true,
      'already_cancelled', true,
      'prior_cs', nullif(trim(coalesce(v_row.stripe_checkout_session_id, '')), '')
    );
  END IF;

  IF v_st NOT IN (
    'reserva_pendente', 'reservado', 'pendente', 'aguarda_confirmacao'
  ) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_unpaid', 'status', v_st);
  END IF;

  IF coalesce(v_row.amount_paid_cents, 0) > 0
     OR nullif(trim(coalesce(v_row.stripe_payment_intent_id, '')), '') IS NOT NULL
     OR nullif(trim(coalesce(v_row.stripe_refund_id, '')), '') IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'has_payment_authority');
  END IF;

  v_prior_cs := nullif(trim(coalesce(v_row.stripe_checkout_session_id, '')), '');

  PERFORM set_config('batata.allow_internal_order_cols', '1', true);
  UPDATE public.orders
  SET status = 'cancelado',
      stripe_checkout_session_id = null
  WHERE id = p_order_id;

  RETURN jsonb_build_object(
    'ok', true,
    'order_id', p_order_id,
    'prior_cs', v_prior_cs,
    'by_service', v_service
  );
END;
$$;
