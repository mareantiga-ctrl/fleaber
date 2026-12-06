-- A2 Mission 312 E81 residuals:
-- DE-312-21: allowlist proposta aceite/recusada (+ stems already used by clients)
-- DE-312-15: reassert KPI quarantine exclusion + quarantine RLS/grants (no TRUNCATE reopen)
-- Does NOT reopen SEC-007 profiles SELECT or anon TRUNCATE (#38).

CREATE OR REPLACE FUNCTION public.batata_chat_client_notes_allowed(p_text text)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
AS $function$
  SELECT
    length(trim(coalesce(p_text, ''))) = 0
    OR lower(trim(p_text)) IN (
      'stripe_paid_direct',
      'ok',
      'paguei',
      'pago',
      'comprovativo',
      'comprovativo anexo',
      'obrigado',
      'ja enviei',
      'já enviei',
      'segue o comprovativo anexo por favor',
      'pedido de cancelamento',
      'cancelamento aceite',
      'cancelamento recusado',
      'nova mensagem',
      'mensagem',
      'proposta',
      'nova proposta',
      'proposta aceite',
      'proposta recusada',
      'reserva',
      'reserva cancelada',
      'reserva aceite',
      'reserva recusada',
      'reserva do conjunto cancelada',
      'encomenda',
      'encomenda enviada',
      'encomenda concluída',
      'encomenda concluida',
      'artigo enviado',
      'em trânsito',
      'em transito',
      'disponível no ponto',
      'disponivel no ponto',
      'aceitação dpd',
      'aceitacao dpd',
      'entrega em mão confirmada',
      'entrega em mao confirmada',
      'prémio da rifa · entrega em mão combinada',
      'premio da rifa · entrega em mao combinada',
      'foto',
      'imagem'
    );
$function$;

-- KPI views must exclude quarantined orders (security_invoker).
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
GRANT SELECT ON public.orders_commercial_kpi TO authenticated, service_role;
GRANT SELECT ON public.commissions_commercial_kpi TO authenticated, service_role;

ALTER TABLE public.ops_finance_quarantine ENABLE ROW LEVEL SECURITY;
DO $$ BEGIN
  ALTER TABLE public.ops_finance_quarantine FORCE ROW LEVEL SECURITY;
EXCEPTION WHEN others THEN NULL;
END $$;

DROP POLICY IF EXISTS ops_finance_quarantine_select_own ON public.ops_finance_quarantine;
CREATE POLICY ops_finance_quarantine_select_own
  ON public.ops_finance_quarantine
  FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.orders o
      WHERE o.id = ops_finance_quarantine.order_id
        AND (o.buyer_id = auth.uid() OR o.seller_id = auth.uid())
    )
  );

REVOKE ALL ON TABLE public.ops_finance_quarantine FROM anon;
GRANT SELECT ON TABLE public.ops_finance_quarantine TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.ops_finance_quarantine TO service_role;

-- Pairing claim: keep anon off create; claim stays edge/service.
DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT p.oid::regprocedure AS sig
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname IN ('batata_ps_create_pairing', 'batata_ps_claim_pairing')
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM anon', r.sig);
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC', r.sig);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO service_role', r.sig);
  END LOOP;
EXCEPTION WHEN others THEN
  RAISE NOTICE 'a2_312_e81 pairing revoke skipped: %', SQLERRM;
END $$;

NOTIFY pgrst, 'reload schema';
