-- Mission 284 / F-A1-283-004 follow-up
-- Permissive OR: chat_media_select_authenticated_278 allowed ALL product_photos/%
-- and bypassed owner-only 284 policy. Drop broad SELECT; keep owner-scoped policies.
-- CDN public GET unchanged (bucket public=true).

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_tables WHERE schemaname = 'storage' AND tablename = 'objects'
  ) THEN
    RETURN;
  END IF;

  DROP POLICY IF EXISTS chat_media_select_authenticated_278 ON storage.objects;
  DROP POLICY IF EXISTS chat_media_select_authenticated_2741 ON storage.objects;
  DROP POLICY IF EXISTS chat_media_public_catalog_select ON storage.objects;

  -- Ensure 284 owner catalog policy exists
  DROP POLICY IF EXISTS chat_media_catalog_select_authenticated_284 ON storage.objects;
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
        OR (
          name LIKE 'profile_photos/%'
          AND name LIKE ('profile_photos/' || auth.uid()::text || '/%')
        )
        OR name LIKE 'live_item_photos/%'
        OR name LIKE 'live_raffle_prize/%'
      )
    );

  COMMENT ON POLICY chat_media_catalog_select_authenticated_284 ON storage.objects IS
    '284.1 F-A1-283-004: drop broad 278 SELECT; product/profile photos list owner-only; CDN GET public.';
END $$;
