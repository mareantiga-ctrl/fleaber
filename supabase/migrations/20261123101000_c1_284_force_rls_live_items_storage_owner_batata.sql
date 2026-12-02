-- Mission 284 / F-A1-283-002 + F-A1-283-004
-- FORCE RLS on live_items; authenticated Storage list only own product_photos/<uid>/.
-- Public CDN GET via bucket public=true preserved.
-- BATATA: keep marketplace photo display via getPublicUrl.

BEGIN;

ALTER TABLE public.live_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.live_items FORCE ROW LEVEL SECURITY;

COMMENT ON TABLE public.live_items IS
  '284 F-A1-283-002: FORCE RLS (defense-in-depth; policies unchanged).';

COMMIT;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_tables WHERE schemaname = 'storage' AND tablename = 'objects'
  ) THEN
    RETURN;
  END IF;

  DROP POLICY IF EXISTS chat_media_catalog_select_authenticated_282 ON storage.objects;
  DROP POLICY IF EXISTS chat_media_catalog_select_authenticated_284 ON storage.objects;

  -- Own-prefix list for product_photos; other catalog prefixes stay readable for
  -- authenticated (profile/live thumbs in-app). Marketplace CDN remains public GET.
  CREATE POLICY chat_media_catalog_select_authenticated_284
    ON storage.objects
    FOR SELECT
    TO authenticated
    USING (
      bucket_id = 'chat_media'
      AND (
        (
          name LIKE 'product_photos/%'
          AND name LIKE ('product_photos/' || auth.uid()::text || '/%')
        )
        OR name LIKE 'profile_photos/%'
        OR name LIKE 'live_item_photos/%'
        OR name LIKE 'live_raffle_prize/%'
      )
    );

  COMMENT ON POLICY chat_media_catalog_select_authenticated_284 ON storage.objects IS
    '284 F-A1-283-004: product_photos list owner-only; CDN public GET unchanged.';
END $$;
