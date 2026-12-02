-- Mission 274.1 — record Fleaber commission at liquidate (settle), idempotent with wallet release.
-- Amount authority: batata_order_amount + batata_order_commission_amount (same as wallet release).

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

  v_base := public.batata_order_amount(v_order);
  v_commission := public.batata_order_commission_amount(v_base);

  RETURN public.batata_record_fleaber_commission_once(
    p_order_id,
    v_commission,
    'protection_fee',
    'Taxa de Proteção Fleaber'
  );
END;
$$;

REVOKE ALL ON FUNCTION public.batata_record_fleaber_commission_on_liquidate(uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.batata_record_fleaber_commission_on_liquidate(uuid)
  TO service_role;