
BEGIN;

CREATE TABLE IF NOT EXISTS public.stripe_webhook_events (
  stripe_event_id text PRIMARY KEY,
  event_type text NOT NULL,
  livemode boolean NOT NULL DEFAULT false,
  received_at timestamptz NOT NULL DEFAULT now(),
  processed_at timestamptz,
  process_status text NOT NULL DEFAULT 'received'
    CHECK (process_status IN ('received','processed','ignored','error')),
  order_id uuid,
  tip_id uuid,
  payload_digest text,
  error_message text
);

ALTER TABLE public.stripe_webhook_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.stripe_webhook_events FORCE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.stripe_webhook_events FROM anon, authenticated, public;
GRANT SELECT, INSERT, UPDATE ON TABLE public.stripe_webhook_events TO service_role;

DROP POLICY IF EXISTS stripe_webhook_events_deny_all ON public.stripe_webhook_events;
CREATE POLICY stripe_webhook_events_deny_all
  ON public.stripe_webhook_events
  FOR ALL
  TO anon, authenticated
  USING (false)
  WITH CHECK (false);

COMMIT;
