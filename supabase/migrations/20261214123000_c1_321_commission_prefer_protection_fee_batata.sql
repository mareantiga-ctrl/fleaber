-- Mission 321 C1 — LM-00798
-- Commission at liquidate must prefer the protection_fee actually charged at
-- checkout (commerce_checkout_attempts.protection_fee_cents), not the reverse
-- derivation from order total (which drifts when amount_paid ≠ items+ship+fee).

CREATE OR REPLACE FUNCTION public.batata_record_fleaber_commission_on_liquidate(p_order_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_order public.orders%rowtype;
  v_base numeric;
  v_commission numeric;
  v_prot_cents integer;
BEGIN
  IF p_order_id IS NULL THEN
    RETURN false;
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN
    RETURN false;
  END IF;

  IF lower(coalesce(v_order.status, '')) NOT IN (
    'pago', 'enviado', 'entregue', 'concluido', 'concluído'
  ) THEN
    RETURN false;
  END IF;

  -- Prefer protection fee charged at checkout begin/CPI.
  v_prot_cents := null;
  IF v_order.checkout_attempt_id IS NOT NULL THEN
    SELECT a.protection_fee_cents
      INTO v_prot_cents
    FROM public.commerce_checkout_attempts a
    WHERE a.id = v_order.checkout_attempt_id;
  END IF;

  -- Fallback: latest attempt hold for same buyer + live_item/product.
  IF (v_prot_cents IS NULL OR v_prot_cents <= 0)
     AND v_order.buyer_id IS NOT NULL THEN
    SELECT a.protection_fee_cents
      INTO v_prot_cents
    FROM public.commerce_checkout_holds h
    JOIN public.commerce_checkout_attempts a ON a.id = h.attempt_id
    WHERE h.buyer_id = v_order.buyer_id
      AND coalesce(a.protection_fee_cents, 0) > 0
      AND (
        (v_order.live_item_id IS NOT NULL AND h.live_item_id = v_order.live_item_id)
        OR (v_order.product_id IS NOT NULL AND h.product_id = v_order.product_id)
      )
    ORDER BY h.created_at DESC NULLS LAST
    LIMIT 1;
  END IF;

  IF v_prot_cents IS NOT NULL AND v_prot_cents > 0 THEN
    v_commission := round((v_prot_cents::numeric) / 100.0, 2);
  ELSE
    -- Fallback for legacy rows without attempt protection fee.
    v_base := public.batata_order_amount(v_order);
    v_commission := public.batata_order_commission_amount(v_base);
  END IF;

  RETURN public.batata_record_fleaber_commission_once(
    p_order_id,
    v_commission,
    'protection_fee',
    'Taxa de Proteção Fleaber'
  );
END;
$$;

COMMENT ON FUNCTION public.batata_record_fleaber_commission_on_liquidate(uuid) IS
  'LM-00798 / 321: prefer attempt.protection_fee_cents at liquidate; fallback reverse total.';

REVOKE ALL ON FUNCTION public.batata_record_fleaber_commission_on_liquidate(uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.batata_record_fleaber_commission_on_liquidate(uuid)
  TO service_role;
