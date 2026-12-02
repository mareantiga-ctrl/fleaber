-- Mission 282 / F-A1-281-001
-- Keep bucket public=true so getPublicUrl CDN works.
-- Remove anon SELECT on catalog prefixes (blocks Storage list API).
-- Authenticated keep catalog SELECT for in-app pickers if needed.
-- BATATA: do not flip public=false; do not touch fleaber_private.

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_tables WHERE schemaname = 'storage' AND tablename = 'objects'
  ) THEN
    RETURN;
  END IF;

  DROP POLICY IF EXISTS chat_media_public_catalog_select ON storage.objects;

  -- Authenticated may still list/select catalog prefixes (own upload UX).
  DROP POLICY IF EXISTS chat_media_catalog_select_authenticated_282 ON storage.objects;
  CREATE POLICY chat_media_catalog_select_authenticated_282
    ON storage.objects
    FOR SELECT
    TO authenticated
    USING (
      bucket_id = 'chat_media'
      AND (
        name LIKE 'product_photos/%'
        OR name LIKE 'profile_photos/%'
        OR name LIKE 'live_item_photos/%'
        OR name LIKE 'live_raffle_prize/%'
      )
    );

  COMMENT ON POLICY chat_media_catalog_select_authenticated_282 ON storage.objects IS
    '282 F-A1-281-001: catalog SELECT for authenticated only; anon list denied; public CDN GET via bucket public=true.';
END $$;
