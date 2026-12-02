-- C1-296.1 — Proteção estrutural dos campos financeiros em orders.
-- Causa: batata_orders_guard_money_columns era SECURITY DEFINER e fazia
--   IF current_user IN ('postgres',…) → sempre verdadeiro (owner) → no-op para JWT.
-- Solução: permitir só service_role / session admin / GUC batata.allow_internal_order_cols
--   (já usado por begin e RPCs de comércio). JWT directo congela colunas de dinheiro.
-- BATATA: não enfraquece RLS; disputa continua com trigger INVOKER dedicado (296).

begin;

CREATE OR REPLACE FUNCTION public.batata_orders_guard_money_columns()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  jwt_role text := coalesce(
    nullif(current_setting('request.jwt.claim.role', true), ''),
    nullif(auth.role(), ''),
    ''
  );
  allow_internal text := coalesce(
    nullif(current_setting('batata.allow_internal_order_cols', true), ''),
    ''
  );
BEGIN
  -- Edge / service_role JWT
  IF jwt_role IN ('service_role', 'supabase_admin') THEN
    RETURN NEW;
  END IF;

  -- Sessões admin reais (não confundir com current_user dentro de DEFINER)
  IF session_user IN ('postgres', 'supabase_admin', 'service_role') THEN
    RETURN NEW;
  END IF;

  -- RPCs de comércio (begin/settle helpers) activam este GUC localmente
  IF allow_internal = '1' THEN
    RETURN NEW;
  END IF;

  IF TG_OP = 'UPDATE' THEN
    NEW.amount_paid_cents := OLD.amount_paid_cents;
    NEW.price_total := OLD.price_total;
    NEW.stripe_payment_intent_id := OLD.stripe_payment_intent_id;
    NEW.stripe_checkout_session_id := OLD.stripe_checkout_session_id;
    NEW.stripe_refund_id := OLD.stripe_refund_id;
    NEW.shipping_cents_charged := OLD.shipping_cents_charged;
    NEW.contract_unit_cents := OLD.contract_unit_cents;
    NEW.contract_qty := OLD.contract_qty;
    NEW.stock_units_applied := OLD.stock_units_applied;
    NEW.stripe_dispute_status := OLD.stripe_dispute_status;

    IF lower(coalesce(NEW.status, '')) IN ('pago', 'paid')
       AND lower(coalesce(OLD.status, '')) NOT IN ('pago', 'paid') THEN
      -- Cliente JWT não marca pago — settle é server-side
      NEW.status := OLD.status;
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;

COMMENT ON FUNCTION public.batata_orders_guard_money_columns() IS
  'C1-296.1: congela colunas financeiras para JWT; bypass service_role/session admin/GUC allow_internal_order_cols.';

-- Garantir trigger presente (idempotente)
DROP TRIGGER IF EXISTS trg_batata_orders_guard_money_columns ON public.orders;
CREATE TRIGGER trg_batata_orders_guard_money_columns
  BEFORE UPDATE ON public.orders
  FOR EACH ROW
  EXECUTE FUNCTION public.batata_orders_guard_money_columns();

REVOKE ALL ON FUNCTION public.batata_orders_guard_money_columns() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.batata_orders_guard_money_columns() TO service_role;

commit;
