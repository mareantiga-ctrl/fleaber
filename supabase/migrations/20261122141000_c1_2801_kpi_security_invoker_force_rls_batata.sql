-- Mission 280.1 / A1-F05 + F-A1-006
-- KPI views: security_invoker + tight grants.
-- FORCE RLS on residual sensitive tables.

-- Recreate KPI views with security_invoker (PG15+)
CREATE OR REPLACE VIEW public.orders_commercial_kpi
WITH (security_invoker = true)
AS
SELECT o.*
FROM public.orders o
WHERE NOT EXISTS (
  SELECT 1 FROM public.ops_finance_quarantine q WHERE q.order_id = o.id
);

CREATE OR REPLACE VIEW public.commissions_commercial_kpi
WITH (security_invoker = true)
AS
SELECT c.*
FROM public.fleaber_commissions c
WHERE NOT EXISTS (
  SELECT 1 FROM public.ops_finance_quarantine q WHERE q.order_id = c.order_id
);

REVOKE ALL ON public.orders_commercial_kpi FROM PUBLIC, anon;
REVOKE ALL ON public.commissions_commercial_kpi FROM PUBLIC, anon;
-- Invoker + RLS: authenticated only sees own rows; service_role for ops
GRANT SELECT ON public.orders_commercial_kpi TO authenticated, service_role;
GRANT SELECT ON public.commissions_commercial_kpi TO authenticated, service_role;

-- FORCE RLS gaps (A1-F006)
DO $$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'commerce_guest_sessions',
    'order_dispute_replies',
    'stripe_disputes',
    'stripe_dispute_evidence_uploads'
  ]
  LOOP
    IF EXISTS (
      SELECT 1 FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
      WHERE n.nspname = 'public' AND c.relname = t AND c.relkind = 'r'
    ) THEN
      EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
      EXECUTE format('ALTER TABLE public.%I FORCE ROW LEVEL SECURITY', t);
      RAISE NOTICE '280.1 FORCE RLS %', t;
    END IF;
  END LOOP;
END $$;

NOTIFY pgrst, 'reload schema';
