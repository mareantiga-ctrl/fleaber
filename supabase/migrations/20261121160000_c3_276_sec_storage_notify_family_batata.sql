-- Mission 276 — A-275-001 / A-275-002 / family audit
-- 1) DROP overlapping permissive chat_media *_268 write policies (cross-user OR hole).
-- 2) Keep owner-scoped chat_media_auth_* policies (product_photos/{uid}/…).
-- 3) REVOKE notify wallet helpers from authenticated (service_role only).
-- 4) Tighten seller_bundle_discounts SELECT to own seller (or public marketing via hub views).

-- A-275-001
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM storage.buckets WHERE id = 'chat_media') THEN
    RAISE NOTICE 'chat_media missing';
    RETURN;
  END IF;

  DROP POLICY IF EXISTS chat_media_insert_auth_268 ON storage.objects;
  DROP POLICY IF EXISTS chat_media_update_auth_268 ON storage.objects;
  DROP POLICY IF EXISTS chat_media_delete_auth_268 ON storage.objects;

  -- Ensure owner-scoped policies exist (idempotent recreate)
  DROP POLICY IF EXISTS chat_media_auth_insert ON storage.objects;
  CREATE POLICY chat_media_auth_insert
    ON storage.objects
    FOR INSERT
    TO authenticated
    WITH CHECK (
      bucket_id = 'chat_media'
      AND auth.uid() IS NOT NULL
      AND name NOT LIKE 'chat_uploads/%'
      AND (
        name LIKE ('product_photos/' || auth.uid()::text || '/%')
        OR name LIKE ('avatars/' || auth.uid()::text || '/%')
        OR name LIKE ('raffle/' || auth.uid()::text || '/%')
        OR name LIKE ('live/' || auth.uid()::text || '/%')
      )
    );

  DROP POLICY IF EXISTS chat_media_auth_update_own ON storage.objects;
  CREATE POLICY chat_media_auth_update_own
    ON storage.objects
    FOR UPDATE
    TO authenticated
    USING (
      bucket_id = 'chat_media'
      AND auth.uid() IS NOT NULL
      AND name LIKE ('product_photos/' || auth.uid()::text || '/%')
    )
    WITH CHECK (
      bucket_id = 'chat_media'
      AND auth.uid() IS NOT NULL
      AND name LIKE ('product_photos/' || auth.uid()::text || '/%')
    );

  DROP POLICY IF EXISTS chat_media_auth_delete_own ON storage.objects;
  CREATE POLICY chat_media_auth_delete_own
    ON storage.objects
    FOR DELETE
    TO authenticated
    USING (
      bucket_id = 'chat_media'
      AND auth.uid() IS NOT NULL
      AND name LIKE ('product_photos/' || auth.uid()::text || '/%')
    );
END $$;

-- A-275-002 + family: wallet notify SECDEFs = service_role only
DO $$
DECLARE
  r record;
  names text[] := ARRAY[
    'batata_notify_wallet_funds_released',
    'batata_notify_wallet_payout_sent'
  ];
  n text;
BEGIN
  FOREACH n IN ARRAY names LOOP
    FOR r IN
      SELECT pg_get_function_identity_arguments(p.oid) AS args
      FROM pg_proc p
      JOIN pg_namespace ns ON ns.oid = p.pronamespace
      WHERE ns.nspname = 'public' AND p.proname = n
    LOOP
      EXECUTE format(
        'REVOKE ALL ON FUNCTION public.%I(%s) FROM PUBLIC, anon, authenticated',
        n, r.args
      );
      EXECUTE format(
        'GRANT EXECUTE ON FUNCTION public.%I(%s) TO service_role',
        n, r.args
      );
    END LOOP;
  END LOOP;
END $$;

-- Harden body: refuse non-service callers even if grant regresses
CREATE OR REPLACE FUNCTION public.batata_notify_wallet_funds_released(
  p_seller_id uuid,
  p_order_id uuid,
  p_amount_eur numeric
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_amt text;
  v_nid uuid;
  v_role text := coalesce(auth.role(), '');
BEGIN
  IF v_role IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  IF p_seller_id IS NULL OR p_order_id IS NULL OR coalesce(p_amount_eur, 0) <= 0 THEN
    RETURN NULL;
  END IF;
  v_amt := trim(to_char(round(p_amount_eur, 2), 'FM999999990.00'));
  v_nid := public.batata_emit_user_notification_trusted(
    p_seller_id,
    'wallet_funds_released',
    'Saldo libertado',
    'Foram creditados ' || v_amt || ' € na tua carteira Fleaber.',
    NULL, NULL, NULL, NULL,
    'wallet_release:' || p_order_id::text
  );
  RETURN v_nid;
END;
$$;

REVOKE ALL ON FUNCTION public.batata_notify_wallet_funds_released(uuid, uuid, numeric)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.batata_notify_wallet_funds_released(uuid, uuid, numeric)
  TO service_role;

-- A-275-004 seller_bundle_discounts
DO $$
BEGIN
  IF to_regclass('public.seller_bundle_discounts') IS NULL THEN
    RETURN;
  END IF;
  DROP POLICY IF EXISTS seller_bundle_discounts_select ON public.seller_bundle_discounts;
  CREATE POLICY seller_bundle_discounts_select
    ON public.seller_bundle_discounts
    FOR SELECT
    TO authenticated
    USING (seller_id = auth.uid());
  -- anon: no SELECT (hub uses sanitized views if needed)
  DROP POLICY IF EXISTS seller_bundle_discounts_select_anon ON public.seller_bundle_discounts;
END $$;

NOTIFY pgrst, 'reload schema';
