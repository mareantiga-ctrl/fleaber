-- Mission 280.1 / A1-F04 (assert) — superseded leak fix in 20261122146000.
-- Keep fleaber_private public=false; do NOT create cross-bucket OR policies.

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM storage.buckets WHERE id = 'fleaber_private') THEN
    RAISE NOTICE 'fleaber_private missing';
    RETURN;
  END IF;
  UPDATE storage.buckets SET public = false
  WHERE id = 'fleaber_private' AND public IS DISTINCT FROM false;
END $$;
