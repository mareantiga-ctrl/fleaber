-- Mission 278 / P1 batch — S1-005 chat_media SELECT, S1-007 FORCE RLS, S1-006 guest rate.
-- BATATA: bucket chat_media stays public=true (product_photos CDN via getPublicUrl); no chat/proofs in bucket.

-- ---------------------------------------------------------------------------
-- S1-20261121-005 — tighten authenticated Storage SELECT; keep public catalog prefixes
-- Decision (278): public=true intentional for marketplace product_photos/* URLs;
-- Storage API SELECT for authenticated limited to catalog prefixes + own media paths;
-- chat_uploads/order_proofs/order_disputes denied (sensitive → fleaber_private).
-- ---------------------------------------------------------------------------
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM storage.buckets WHERE id = 'chat_media') THEN
    RAISE NOTICE 'chat_media missing — skip 278 storage';
    RETURN;
  END IF;

  DROP POLICY IF EXISTS chat_media_select_authenticated_2741 ON storage.objects;
  DROP POLICY IF EXISTS chat_media_select_authenticated_278 ON storage.objects;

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

  CREATE POLICY chat_media_select_authenticated_278
    ON storage.objects
    FOR SELECT
    TO authenticated
    USING (
      bucket_id = 'chat_media'
      AND name NOT LIKE 'chat_uploads/%'
      AND name NOT LIKE 'order_proofs/%'
      AND name NOT LIKE 'order_disputes/%'
      AND (
        name LIKE 'product_photos/%'
        OR name LIKE 'profile_photos/%'
        OR name LIKE 'live_item_photos/%'
        OR name LIKE 'live_raffle_prize/%'
        OR (
          auth.uid() IS NOT NULL
          AND (
            name LIKE ('product_photos/' || auth.uid()::text || '/%')
            OR name LIKE ('avatars/' || auth.uid()::text || '/%')
            OR name LIKE ('live/' || auth.uid()::text || '/%')
            OR name LIKE ('raffle/' || auth.uid()::text || '/%')
          )
        )
      )
    );
END $$;

COMMENT ON POLICY chat_media_public_catalog_select ON storage.objects IS
  '278: public CDN prefixes only (product_photos etc); bucket public=true by design.';

-- ---------------------------------------------------------------------------
-- S1-20261121-007 — FORCE RLS on residual sensitive tables (defense-in-depth)
-- ---------------------------------------------------------------------------
DO $$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'moloni_oauth_tokens',
    'device_push_tokens',
    'seller_device_tokens',
    'order_disputes',
    'stripe_checkout_events',
    'batata_stripe_verified_ops'
  ]
  LOOP
    BEGIN
      EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
      EXECUTE format('ALTER TABLE public.%I FORCE ROW LEVEL SECURITY', t);
    EXCEPTION
      WHEN undefined_table THEN
        RAISE NOTICE '278 FORCE RLS skip missing %', t;
      WHEN OTHERS THEN
        RAISE NOTICE '278 FORCE RLS %: %', t, SQLERRM;
    END;
  END LOOP;
END $$;

-- ---------------------------------------------------------------------------
-- S1-20261121-006 — guest session: tighter global cap + document per-IP gap (Edge)
-- Per-IP mint requires p_client_ip from Edge; not added here (BATATA).
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.batata_commerce_guest_session_create(p_ttl_seconds integer DEFAULT 86400)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_id uuid := gen_random_uuid();
  v_token text;
  v_hash text;
  v_ttl int := least(greatest(coalesce(p_ttl_seconds, 86400), 900), 86400);
  v_exp timestamptz;
  v_recent int := 0;
begin
  -- Global cap (278): 32 / 10 min (was 40). Per-IP: see COMMENT — Edge rate preferred.
  select count(*)::int into v_recent
  from public.commerce_guest_sessions g
  where g.created_at > timezone('utc', now()) - interval '10 minutes';

  if v_recent >= 32 then
    return jsonb_build_object('ok', false, 'error', 'guest_session_rate_limited');
  end if;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  v_hash := encode(extensions.digest(v_token, 'sha256'), 'hex');
  v_exp := timezone('utc', now()) + make_interval(secs => v_ttl);

  insert into public.commerce_guest_sessions (id, token_hash, expires_at)
  values (v_id, v_hash, v_exp);

  return jsonb_build_object(
    'ok', true,
    'guest_session_id', v_id,
    'guest_token', v_token,
    'expires_at', v_exp
  );
end;
$function$;

COMMENT ON FUNCTION public.batata_commerce_guest_session_create(integer) IS
  '278: global rate 32/10min. Per-IP abuse control: PARTIAL — needs Edge/p_client_ip (not in PostgREST body today).';

NOTIFY pgrst, 'reload schema';