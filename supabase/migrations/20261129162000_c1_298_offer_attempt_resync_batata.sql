-- C1-298 / F-A2-2973-001 — Após oferta aceite, ressincronizar attempt.items_cents
-- com Σ contract_unit_cents das orders (preço negociado), não o preço de lista.

begin;

CREATE OR REPLACE FUNCTION public.batata_commerce_resync_attempt_from_contracts(
  p_attempt_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_items int := 0;
  v_ship int := 0;
  v_prot int := 0;
  v_total int := 0;
  v_status text;
  v_offer_bound boolean := false;
BEGIN
  IF p_attempt_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'missing_attempt');
  END IF;

  PERFORM set_config('batata.allow_internal_order_cols', '1', true);

  SELECT lower(coalesce(status, '')), coalesce(shipping_cents, 0)
    INTO v_status, v_ship
  FROM public.commerce_checkout_attempts
  WHERE id = p_attempt_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'attempt_not_found');
  END IF;

  IF v_status IN ('paid', 'pago', 'cancelled', 'canceled', 'expired', 'failed', 'void') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'attempt_not_resyncable', 'status', v_status);
  END IF;

  SELECT coalesce(sum(
           greatest(coalesce(o.contract_unit_cents, 0), 0)
           * greatest(coalesce(o.contract_qty, o.quantity, 1), 1)
         ), 0)::int,
         bool_or(o.product_offer_id IS NOT NULL)
    INTO v_items, v_offer_bound
  FROM public.orders o
  WHERE o.checkout_attempt_id = p_attempt_id
    AND lower(coalesce(o.status, '')) NOT IN (
      'cancelado', 'cancelled', 'canceled', 'expirado', 'expired'
    );

  IF v_items <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'no_contract_items');
  END IF;

  -- Só reescreve totais quando há oferta ligada OU mismatch já existe.
  IF NOT v_offer_bound THEN
    -- Ainda assim permite heal se items_cents diverge dos contratos.
    IF EXISTS (
      SELECT 1 FROM public.commerce_checkout_attempts a
      WHERE a.id = p_attempt_id AND a.items_cents = v_items
    ) THEN
      RETURN jsonb_build_object('ok', true, 'unchanged', true, 'items_cents', v_items);
    END IF;
  END IF;

  v_prot := public.batata_commerce_protection_fee_cents(v_items, v_ship);
  v_total := v_items + v_ship + v_prot;

  UPDATE public.commerce_checkout_attempts
  SET items_cents = v_items,
      protection_fee_cents = v_prot,
      total_cents = v_total
  WHERE id = p_attempt_id;

  RETURN jsonb_build_object(
    'ok', true,
    'attempt_id', p_attempt_id,
    'items_cents', v_items,
    'shipping_cents', v_ship,
    'protection_fee_cents', v_prot,
    'total_cents', v_total,
    'offer_bound', v_offer_bound
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.batata_commerce_resync_attempt_from_contracts(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.batata_commerce_resync_attempt_from_contracts(uuid)
  TO authenticated, service_role;

-- Trigger: ao selar product_offer_id / contract na order → resync attempt
CREATE OR REPLACE FUNCTION public.batata_orders_resync_attempt_on_offer_seal()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF NEW.checkout_attempt_id IS NULL THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'UPDATE'
     AND (
       NEW.product_offer_id IS DISTINCT FROM OLD.product_offer_id
       OR NEW.contract_unit_cents IS DISTINCT FROM OLD.contract_unit_cents
       OR NEW.contract_qty IS DISTINCT FROM OLD.contract_qty
       OR NEW.price_total IS DISTINCT FROM OLD.price_total
     ) THEN
    BEGIN
      PERFORM public.batata_commerce_resync_attempt_from_contracts(NEW.checkout_attempt_id);
    EXCEPTION WHEN OTHERS THEN
      RAISE WARNING 'attempt_resync_on_offer failed order=% err=%', NEW.id, SQLERRM;
    END;
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_batata_orders_resync_attempt_on_offer_seal ON public.orders;
CREATE TRIGGER trg_batata_orders_resync_attempt_on_offer_seal
  AFTER UPDATE OF product_offer_id, contract_unit_cents, contract_qty, price_total
  ON public.orders
  FOR EACH ROW
  EXECUTE FUNCTION public.batata_orders_resync_attempt_on_offer_seal();

REVOKE ALL ON FUNCTION public.batata_orders_resync_attempt_on_offer_seal() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.batata_orders_resync_attempt_on_offer_seal() TO service_role;

-- Heal attempts com oferta já selada e items_cents desalinhados
DO $$
DECLARE
  r record;
  n int := 0;
  j jsonb;
BEGIN
  FOR r IN
    SELECT DISTINCT a.id
    FROM public.commerce_checkout_attempts a
    JOIN public.orders o ON o.checkout_attempt_id = a.id
    WHERE o.product_offer_id IS NOT NULL
      AND o.contract_unit_cents IS NOT NULL
      AND lower(coalesce(a.status, '')) NOT IN (
        'paid', 'pago', 'cancelled', 'canceled', 'expired', 'failed', 'void'
      )
      AND a.items_cents IS DISTINCT FROM (
        o.contract_unit_cents * greatest(coalesce(o.contract_qty, o.quantity, 1), 1)
      )
    LIMIT 100
  LOOP
    j := public.batata_commerce_resync_attempt_from_contracts(r.id);
    IF coalesce((j->>'ok')::boolean, false) THEN
      n := n + 1;
    END IF;
  END LOOP;
  RAISE NOTICE 'C1-298 healed offer attempts=%', n;
END $$;

commit;
