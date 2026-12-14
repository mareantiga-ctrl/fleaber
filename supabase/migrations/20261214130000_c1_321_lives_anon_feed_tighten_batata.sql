-- Mission 321 C1 / LM-01461 — anon must not SELECT the full ended-lives backlog
-- from base table `lives`. Hub gravados use hub_lives_public (security_barrier).
-- Anon discovery = live+active+hub_published only. Stream keys stay column-denied.

BEGIN;

DROP POLICY IF EXISTS "lives_select_feed_or_owner" ON public.lives;
CREATE POLICY "lives_select_feed_or_owner"
  ON public.lives
  FOR SELECT
  TO anon, authenticated
  USING (
    auth.uid() = seller_id
    OR auth.uid() = vendedor_id
    OR (
      lower(trim(coalesce(status, ''))) = 'live'
      AND coalesce(is_active, false) = true
      AND public.batata_profile_is_hub_published(
        coalesce(seller_id, vendedor_id)
      )
    )
    OR (
      -- Ended/cancelled backlog: authenticated only (Hub public views for anon).
      coalesce(auth.role(), '') = 'authenticated'
      AND lower(trim(coalesce(status, ''))) IN ('ended', 'cancelled')
      AND public.batata_profile_is_hub_published(
        coalesce(seller_id, vendedor_id)
      )
    )
    OR (
      lower(trim(coalesce(status, ''))) = 'scheduled'
      AND auth.uid() = coalesce(seller_id, vendedor_id)
    )
  );

-- Defense-in-depth: revoke sensitive column SELECT from anon if present.
REVOKE SELECT (
  stream_key,
  mux_stream_key,
  livekit_room_name,
  livekit_egress_id,
  mux_live_id
) ON public.lives FROM anon;

COMMIT;
