-- Mission 274.2 / P2-BUCKET-PUBLIC-chat_media
-- Tighten fleaber_private chat counterparty SELECT to the shared chat_id path.
-- Keep chat_media public for product_photos / catalog only (do NOT flip bucket public=false).
-- Re-assert: no INSERT of chat_uploads into public chat_media; deny SELECT on leftover chat_uploads there.

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM storage.buckets WHERE id = 'fleaber_private'
  ) THEN
    RAISE NOTICE 'fleaber_private bucket missing — skip';
    RETURN;
  END IF;

  -- Drop loose counterparty policy (any path under other uid)
  DROP POLICY IF EXISTS fleaber_private_select_chat_counterparty ON storage.objects;

  -- Participant may read only chat_uploads/{peer}/{this_chat_id}/*
  CREATE POLICY fleaber_private_select_chat_counterparty_2742
    ON storage.objects
    FOR SELECT
    TO authenticated
    USING (
      bucket_id = 'fleaber_private'
      AND auth.uid() IS NOT NULL
      AND name LIKE 'chat_uploads/%'
      AND EXISTS (
        SELECT 1
        FROM public.chats c
        WHERE (
          c.user_a = auth.uid()
          AND c.user_b IS NOT NULL
          AND name LIKE (
            'chat_uploads/' || c.user_b::text || '/' || c.id::text || '/%'
          )
        )
        OR (
          c.user_b = auth.uid()
          AND c.user_a IS NOT NULL
          AND name LIKE (
            'chat_uploads/' || c.user_a::text || '/' || c.id::text || '/%'
          )
        )
      )
    );

  -- Own chat uploads (uploader folder)
  DROP POLICY IF EXISTS fleaber_private_select_own ON storage.objects;
  CREATE POLICY fleaber_private_select_own
    ON storage.objects
    FOR SELECT
    TO authenticated
    USING (
      bucket_id = 'fleaber_private'
      AND auth.uid() IS NOT NULL
      AND (
        name LIKE ('order_proofs/' || auth.uid()::text || '/%')
        OR name LIKE ('order_disputes/' || auth.uid()::text || '/%')
        OR name LIKE ('chat_uploads/' || auth.uid()::text || '/%')
      )
    );
END $$;

-- chat_media: ensure leftover chat_uploads are not selectable via Storage API
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM storage.buckets WHERE id = 'chat_media') THEN
    RETURN;
  END IF;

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
END $$;

NOTIFY pgrst, 'reload schema';
