-- Mission 280.1 / A1-F04 ROOT CAUSE
-- Policy chat_media_deny_legacy_chat_uploads_select used:
--   USING (bucket_id <> 'chat_media' OR name !~ 'chat_uploads/%')
-- As a PERMISSIVE policy granted to anon, that ALLOWED SELECT on every
-- non-chat_media bucket (incl. fleaber_private) → anon listed chat_uploads/.
-- Fix: drop the cross-bucket OR policy; catalog allow stays scoped.

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_tables WHERE schemaname = 'storage' AND tablename = 'objects'
  ) THEN
    RETURN;
  END IF;

  DROP POLICY IF EXISTS chat_media_deny_legacy_chat_uploads_select ON storage.objects;
  DROP POLICY IF EXISTS chat_media_block_sensitive_prefixes ON storage.objects;
  DROP POLICY IF EXISTS fleaber_private_deny_anon_select ON storage.objects;

  -- Re-assert catalog-only public SELECT (chat_media only)
  DROP POLICY IF EXISTS chat_media_public_catalog_select ON storage.objects;
  CREATE POLICY chat_media_public_catalog_select
    ON storage.objects
    FOR SELECT
    TO anon, authenticated
    USING (
      bucket_id = 'chat_media'
      AND (
        name LIKE 'product_photos/%'
        OR name LIKE 'profile_photos/%'
        OR name LIKE 'live_item_photos/%'
        OR name LIKE 'live_raffle_prize/%'
      )
    );
END $$;

COMMENT ON POLICY chat_media_public_catalog_select ON storage.objects IS
  '280.1 A1-F04: catalog CDN only; never use bucket_id <> other_bucket OR patterns for anon';
