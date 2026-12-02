-- Mission 284 / A2-283-F01 + A2-283-F02
-- F01: consumed holds must stamp released_at (hygiene; does not free stock).
-- F02: future transitions to enviado require shipped_at; historical without
--      proof → quarantine (do NOT invent shipped_at).
-- BATATA: TEST only heals; no LIVE wipe.

BEGIN;

-- ---------------------------------------------------------------------------
-- A2-283-F01: backfill + harden consume path helper
-- ---------------------------------------------------------------------------
UPDATE public.commerce_checkout_holds h
SET released_at = coalesce(h.consumed_at, h.expires_at, h.created_at, timezone('utc', now()))
WHERE h.status = 'consumed'
  AND h.released_at IS NULL;

-- Patch common consume UPDATE sites via trigger so future consumes stamp released_at
CREATE OR REPLACE FUNCTION public.batata_holds_stamp_released_on_consume()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF NEW.status = 'consumed' AND NEW.released_at IS NULL THEN
    NEW.released_at := coalesce(NEW.consumed_at, NEW.expires_at, timezone('utc', now()));
  END IF;
  IF NEW.consumed_at IS NULL AND NEW.status = 'consumed' THEN
    NEW.consumed_at := timezone('utc', now());
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_batata_holds_stamp_released_on_consume ON public.commerce_checkout_holds;
CREATE TRIGGER trg_batata_holds_stamp_released_on_consume
  BEFORE INSERT OR UPDATE OF status, consumed_at, released_at
  ON public.commerce_checkout_holds
  FOR EACH ROW
  EXECUTE FUNCTION public.batata_holds_stamp_released_on_consume();

COMMENT ON FUNCTION public.batata_holds_stamp_released_on_consume() IS
  '284 A2-283-F01: consumed holds always get released_at (ops hygiene; stock uses status).';

-- ---------------------------------------------------------------------------
-- A2-283-F02: quarantine historical enviado without ship proof; guard future
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.batata_finance_quarantine (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid,
  live_item_id uuid,
  reason text NOT NULL,
  detail jsonb NOT NULL DEFAULT '{}'::jsonb,
  mission text NOT NULL DEFAULT '284',
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

INSERT INTO public.batata_finance_quarantine (order_id, reason, detail, mission)
SELECT o.id, 'A2-283-F02_enviado_sem_shipped_at',
       jsonb_build_object(
         'status', o.status,
         'created_at', o.created_at,
         'dpd_created_at', o.dpd_created_at,
         'dpd_tracking_code', o.dpd_tracking_code,
         'amount_paid_cents', o.amount_paid_cents,
         'ops_stripe_mode', o.ops_stripe_mode,
         'note', 'no ship proof — shipped_at NOT invented'
       ),
       '284'
FROM public.orders o
WHERE lower(trim(coalesce(o.status, ''))) IN ('enviado', 'shipped')
  AND o.shipped_at IS NULL
  AND o.dpd_created_at IS NULL
  AND coalesce(nullif(trim(o.dpd_tracking_code), ''), '') = ''
  AND NOT EXISTS (
    SELECT 1 FROM public.batata_finance_quarantine q
    WHERE q.order_id = o.id AND q.reason = 'A2-283-F02_enviado_sem_shipped_at'
  );

-- Only backfill when real DPD/ship proof exists
UPDATE public.orders o
SET shipped_at = coalesce(o.dpd_created_at, o.dpd_accept_at)
WHERE lower(trim(coalesce(o.status, ''))) IN ('enviado', 'shipped')
  AND o.shipped_at IS NULL
  AND (o.dpd_created_at IS NOT NULL OR o.dpd_accept_at IS NOT NULL);

CREATE OR REPLACE FUNCTION public.batata_orders_stamp_shipped_at_on_enviado()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF lower(trim(coalesce(NEW.status, ''))) IN ('enviado', 'shipped')
     AND lower(trim(coalesce(OLD.status, ''))) IS DISTINCT FROM lower(trim(coalesce(NEW.status, '')))
     AND NEW.shipped_at IS NULL THEN
    NEW.shipped_at := coalesce(NEW.dpd_created_at, NEW.dpd_accept_at, timezone('utc', now()));
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_batata_orders_stamp_shipped_at_on_enviado ON public.orders;
CREATE TRIGGER trg_batata_orders_stamp_shipped_at_on_enviado
  BEFORE UPDATE OF status ON public.orders
  FOR EACH ROW
  EXECUTE FUNCTION public.batata_orders_stamp_shipped_at_on_enviado();

COMMENT ON FUNCTION public.batata_orders_stamp_shipped_at_on_enviado() IS
  '284 A2-283-F02: transitioning to enviado stamps shipped_at (now or DPD proof).';

COMMIT;
