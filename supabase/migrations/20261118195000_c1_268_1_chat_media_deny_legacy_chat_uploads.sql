
-- Mission 268.1 — block public read of legacy chat_uploads in chat_media bucket.
-- Catalog/profile images remain publicly readable (product marketplace).
BEGIN;

DROP POLICY IF EXISTS chat_media_deny_legacy_chat_uploads_select ON storage.objects;
CREATE POLICY chat_media_deny_legacy_chat_uploads_select
  ON storage.objects
  AS RESTRICTIVE
  FOR SELECT
  TO anon, authenticated
  USING (
    bucket_id <> 'chat_media'
    OR name NOT LIKE 'chat_uploads/%'
  );

COMMIT;
