-- Mission 321 C1 / LM-01344 · LM-01239 — add stripe_event_id to
-- stripe_checkout_events (audit trail). Primary webhook idempotency remains
-- stripe_webhook_events.stripe_event_id (unique).

BEGIN;

ALTER TABLE public.stripe_checkout_events
  ADD COLUMN IF NOT EXISTS stripe_event_id text;

CREATE UNIQUE INDEX IF NOT EXISTS stripe_checkout_events_stripe_event_id_uidx
  ON public.stripe_checkout_events (stripe_event_id)
  WHERE nullif(trim(stripe_event_id), '') IS NOT NULL;

UPDATE public.stripe_checkout_events
SET stripe_event_id = nullif(trim(detail->>'stripe_event_id'), '')
WHERE stripe_event_id IS NULL
  AND nullif(trim(detail->>'stripe_event_id'), '') IS NOT NULL;

COMMIT;
