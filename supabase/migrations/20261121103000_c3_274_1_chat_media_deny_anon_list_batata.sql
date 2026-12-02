-- Mission 274.1 / M273A-P1-001 — block anonymous listing of chat_media (enumeration).
-- BATATA: bucket stays public=true so existing getPublicUrl() /product_photos/… still work.
-- Signed-URL migration for full private bucket is out of scope here.

DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'storage' AND tablename = 'objects'
      AND policyname = 'chat_media_public_select'
  ) THEN
    DROP POLICY chat_media_public_select ON storage.objects;
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'storage' AND tablename = 'objects'
      AND policyname = 'chat_media_public_catalog_select'
  ) THEN
    DROP POLICY chat_media_public_catalog_select ON storage.objects;
  END IF;
EXCEPTION WHEN undefined_table THEN
  RAISE NOTICE 'storage.objects missing — skip chat_media list lockdown';
END $$;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'storage' AND tablename = 'objects'
      AND policyname = 'chat_media_select_authenticated_2741'
  ) THEN
    CREATE POLICY chat_media_select_authenticated_2741
      ON storage.objects FOR SELECT TO authenticated
      USING (
        bucket_id = 'chat_media'
        AND name NOT LIKE 'order_proofs/%'
        AND name NOT LIKE 'order_disputes/%'
      );
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'storage' AND tablename = 'objects'
      AND policyname = 'chat_media_select_service_2741'
  ) THEN
    CREATE POLICY chat_media_select_service_2741
      ON storage.objects FOR SELECT TO service_role
      USING (bucket_id = 'chat_media');
  END IF;
EXCEPTION WHEN undefined_table THEN
  RAISE NOTICE 'storage.objects missing — skip create policies';
END $$;