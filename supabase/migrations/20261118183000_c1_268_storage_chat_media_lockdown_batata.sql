-- Mission 268 / D22-P1-006 (partial, BATATA-safe)
-- chat_media remains public=true because many app surfaces use getPublicUrl
-- (chat, product form, profile photo, live studio). Full private+signed-URL
-- migration is a separate mission. Here we only block anon INSERT/UPDATE/DELETE
-- so unauthenticated clients cannot write the bucket.

DO $$
BEGIN
  -- Ensure public read stays (existing URLs) — do NOT flip public=false here.
  UPDATE storage.buckets
  SET public = true
  WHERE id = 'chat_media';
EXCEPTION WHEN undefined_table THEN
  RAISE NOTICE 'storage.buckets missing — skip';
END $$;

-- Drop anon write policies that target chat_media (keep authenticated + public read)
DO $$
DECLARE
  pol record;
BEGIN
  FOR pol IN
    SELECT policyname, roles, cmd
    FROM pg_policies
    WHERE schemaname = 'storage'
      AND tablename = 'objects'
      AND (
        policyname ILIKE '%chat_media%'
        OR coalesce(qual::text, '') ILIKE '%chat_media%'
        OR coalesce(with_check::text, '') ILIKE '%chat_media%'
      )
      AND cmd IN ('INSERT', 'UPDATE', 'DELETE', 'ALL')
      AND (
        'anon' = ANY (roles)
        OR roles = '{public}'
      )
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON storage.objects', pol.policyname);
    RAISE NOTICE 'dropped anon-write policy %', pol.policyname;
  END LOOP;
EXCEPTION WHEN undefined_table THEN
  RAISE NOTICE 'storage.objects policies skip';
END $$;

-- Authenticated write policies (idempotent)
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname='storage' AND tablename='objects'
      AND policyname='chat_media_insert_auth_268'
  ) THEN
    CREATE POLICY chat_media_insert_auth_268
      ON storage.objects FOR INSERT TO authenticated
      WITH CHECK (bucket_id = 'chat_media' AND auth.uid() IS NOT NULL);
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname='storage' AND tablename='objects'
      AND policyname='chat_media_update_auth_268'
  ) THEN
    CREATE POLICY chat_media_update_auth_268
      ON storage.objects FOR UPDATE TO authenticated
      USING (bucket_id = 'chat_media' AND auth.uid() IS NOT NULL)
      WITH CHECK (bucket_id = 'chat_media' AND auth.uid() IS NOT NULL);
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname='storage' AND tablename='objects'
      AND policyname='chat_media_delete_auth_268'
  ) THEN
    CREATE POLICY chat_media_delete_auth_268
      ON storage.objects FOR DELETE TO authenticated
      USING (bucket_id = 'chat_media' AND auth.uid() IS NOT NULL);
  END IF;
EXCEPTION WHEN undefined_table THEN
  RAISE NOTICE 'storage.objects missing';
END $$;
