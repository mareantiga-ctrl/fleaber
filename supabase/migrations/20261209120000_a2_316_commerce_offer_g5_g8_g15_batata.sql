-- Mission 316 commerce slice (G5 / G7 / G8 / G15)
-- G5: restore authenticated marketing SELECT on seller_bundle_discounts
-- G7/G8: revalidate quotes accepted offer; begin converts offer hold (no double stock)
-- G15: batata_reviews_guard_insert seller branch (Avaliar comprador)

-- ---------------------------------------------------------------------------
-- G5 — Conjuntos discount visible to buyers (LM-00951 / LM-00745)
-- ---------------------------------------------------------------------------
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
    USING (true);
  -- Writes remain own-only (seller_bundle_discounts_upsert_own / ALL policy).
  DROP POLICY IF EXISTS seller_bundle_discounts_select_anon ON public.seller_bundle_discounts;
END $$;

COMMENT ON TABLE public.seller_bundle_discounts IS
  'Mission 316 G5: authenticated buyers may SELECT marketing tiers; writes own-seller only.';

-- ---------------------------------------------------------------------------
-- G15 — Seller reviews (LM-01601 / OWN-E86-SELLER-REVIEW-ORDER-NOT-YOURS)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.batata_reviews_guard_insert()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $fn$
DECLARE
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_order public.orders%rowtype;
  v_verified boolean := false;
  v_want_role text;
BEGIN
  IF v_role IS DISTINCT FROM 'authenticated' OR v_uid IS NULL THEN
    NEW.author_role := public.batata_review_author_role_canonical(NEW.author_role);
    IF NEW.order_id IS NOT NULL THEN
      SELECT * INTO v_order FROM public.orders WHERE id = NEW.order_id;
      IF FOUND THEN
        v_verified :=
          NOT public.batata_is_off_platform_payment(v_order.payment_method)
          AND (
            coalesce(v_order.amount_paid_cents, 0) > 0
            OR nullif(trim(coalesce(v_order.stripe_payment_intent_id, '')), '') IS NOT NULL
          );
      END IF;
    END IF;
    NEW.purchase_verified := v_verified;
    RETURN NEW;
  END IF;

  NEW.is_automatic := false;
  IF NEW.order_id IS NULL THEN
    RAISE EXCEPTION 'review_order_required' USING errcode = '23514';
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = NEW.order_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'review_order_not_yours' USING errcode = '42501';
  END IF;

  v_want_role := public.batata_review_author_role_canonical(NEW.author_role);
  -- Also accept seller intent via target_type=buyer when JWT is the seller.
  IF v_want_role IS DISTINCT FROM 'vendedor'
     AND lower(trim(coalesce(NEW.target_type, ''))) IN ('buyer', 'comprador')
     AND v_order.seller_id IS NOT DISTINCT FROM v_uid THEN
    v_want_role := 'vendedor';
  END IF;

  IF v_want_role = 'vendedor' THEN
    IF v_order.seller_id IS DISTINCT FROM v_uid THEN
      RAISE EXCEPTION 'review_order_not_yours' USING errcode = '42501';
    END IF;
    NEW.author_role := 'vendedor';
    NEW.buyer_id := v_uid; -- author column reuse (existing Flutter contract)
    NEW.target_id := v_order.buyer_id;
    NEW.target_type := coalesce(nullif(trim(NEW.target_type), ''), 'buyer');
  ELSE
    IF v_order.buyer_id IS DISTINCT FROM v_uid THEN
      RAISE EXCEPTION 'review_order_not_yours' USING errcode = '42501';
    END IF;
    NEW.author_role := 'comprador';
    NEW.buyer_id := v_uid;
    NEW.target_id := v_order.seller_id;
    NEW.target_type := coalesce(nullif(trim(NEW.target_type), ''), 'seller');
  END IF;

  IF lower(coalesce(v_order.status, '')) NOT IN ('concluido', 'entregue') THEN
    RAISE EXCEPTION 'review_order_invalid_status' USING errcode = '23514';
  END IF;

  IF NOT public.batata_order_payment_confirmed(
       v_order.payment_method,
       v_order.status,
       v_order.amount_paid_cents,
       v_order.stripe_payment_intent_id
     ) THEN
    RAISE EXCEPTION 'review_order_unpaid' USING errcode = '23514';
  END IF;

  IF public.batata_is_off_platform_payment(v_order.payment_method)
     AND coalesce(v_order.stock_units_applied, 0) <= 0
     AND coalesce(v_order.amount_paid_cents, 0) <= 0 THEN
    RAISE EXCEPTION 'review_order_unpaid' USING errcode = '23514';
  END IF;

  v_verified :=
    NOT public.batata_is_off_platform_payment(v_order.payment_method)
    AND (
      coalesce(v_order.amount_paid_cents, 0) > 0
      OR nullif(trim(coalesce(v_order.stripe_payment_intent_id, '')), '') IS NOT NULL
    );
  NEW.purchase_verified := v_verified;

  IF EXISTS (
    SELECT 1 FROM public.reviews r
    WHERE r.order_id = NEW.order_id
      AND r.buyer_id = v_uid
      AND public.batata_review_author_role_canonical(r.author_role) = NEW.author_role
  ) THEN
    RAISE EXCEPTION 'review_duplicate' USING errcode = '23505';
  END IF;

  RETURN NEW;
END;
$fn$;

DROP TRIGGER IF EXISTS trg_batata_reviews_guard_insert ON public.reviews;
CREATE TRIGGER trg_batata_reviews_guard_insert
  BEFORE INSERT ON public.reviews
  FOR EACH ROW
  EXECUTE FUNCTION public.batata_reviews_guard_insert();

COMMENT ON FUNCTION public.batata_reviews_guard_insert() IS
  'Mission 316 G15: JWT buyer→seller review OR JWT seller→buyer review; no role forge.';

-- ---------------------------------------------------------------------------
-- G7/G8 helpers — resolve accepted offer unit for a checkout line
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.batata_commerce_resolve_offer_unit_cents(
  p_product_id uuid,
  p_buyer_id uuid,
  p_line jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $function$
DECLARE
  v_offer_id uuid;
  v_amount numeric;
  v_order_id uuid;
  v_unit int;
BEGIN
  IF p_product_id IS NULL OR p_buyer_id IS NULL THEN
    RETURN jsonb_build_object('ok', false);
  END IF;

  v_offer_id := nullif(trim(coalesce(p_line->>'product_offer_id', '')), '')::uuid;

  IF v_offer_id IS NOT NULL THEN
    SELECT po.amount INTO v_amount
    FROM public.product_offers po
    WHERE po.id = v_offer_id
      AND po.product_id = p_product_id
      AND po.buyer_id = p_buyer_id
      AND lower(trim(coalesce(po.status, ''))) = 'accepted';
  END IF;

  IF v_amount IS NULL OR v_amount <= 0 THEN
    SELECT o.id, o.product_offer_id, coalesce(po.amount, o.price_total)
      INTO v_order_id, v_offer_id, v_amount
    FROM public.orders o
    LEFT JOIN public.product_offers po ON po.id = o.product_offer_id
    WHERE o.product_id = p_product_id
      AND o.buyer_id = p_buyer_id
      AND o.product_offer_id IS NOT NULL
      AND lower(trim(coalesce(o.status, ''))) IN ('reservado', 'reserva_pendente')
    ORDER BY
      CASE WHEN lower(trim(coalesce(o.status, ''))) = 'reservado' THEN 0 ELSE 1 END,
      o.created_at DESC NULLS LAST
    LIMIT 1;
  END IF;

  IF v_amount IS NULL OR v_amount <= 0 THEN
    SELECT po.id, po.amount
      INTO v_offer_id, v_amount
    FROM public.product_offers po
    WHERE po.product_id = p_product_id
      AND po.buyer_id = p_buyer_id
      AND lower(trim(coalesce(po.status, ''))) = 'accepted'
      AND (po.expires_at IS NULL OR po.expires_at > timezone('utc', now()))
    ORDER BY po.responded_at DESC NULLS LAST, po.created_at DESC NULLS LAST
    LIMIT 1;
  END IF;

  IF v_amount IS NULL OR v_amount <= 0 THEN
    RETURN jsonb_build_object('ok', false);
  END IF;

  v_unit := greatest(round(v_amount * 100)::int, 1);
  RETURN jsonb_build_object(
    'ok', true,
    'unit_cents', v_unit,
    'product_offer_id', v_offer_id,
    'order_id', v_order_id
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.batata_commerce_resolve_offer_unit_cents(uuid, uuid, jsonb)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.batata_commerce_resolve_offer_unit_cents(uuid, uuid, jsonb)
  TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- G7/G8 — revalidate: offer unit + exclude own unpaid holds from availability
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.batata_commerce_checkout_revalidate(
  p_lines jsonb,
  p_shipping_method text,
  p_seller_id uuid DEFAULT NULL,
  p_guest_token text DEFAULT NULL,
  p_delivery jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public, extensions
AS $function$
DECLARE
  v_actor jsonb;
  v_buyer uuid;
  v_guest uuid;
  v_mode text;
  v_line jsonb;
  v_avail jsonb := '[]'::jsonb;
  v_unavail jsonb := '[]'::jsonb;
  v_items_cents int := 0;
  v_ship_cents int;
  v_prot_cents int;
  v_total_cents int;
  v_seller uuid := p_seller_id;
  v_product_id uuid;
  v_live_item_id uuid;
  v_req_id uuid;
  v_avail_req uuid;
  v_qty int;
  v_unit_cents int;
  v_line_cents int;
  v_check jsonb;
  v_price numeric;
  v_bag_changed boolean := false;
  v_idx int := 0;
  v_pseller uuid;
  v_del_check jsonb;
  v_delivery jsonb := coalesce(p_delivery, '{}'::jsonb);
  v_modality text;
  v_offer jsonb;
  v_offer_id uuid;
  v_excl_orders uuid[];
BEGIN
  v_actor := public.batata_commerce_resolve_checkout_actor(p_guest_token);
  IF coalesce((v_actor->>'ok')::boolean, false) IS NOT TRUE THEN
    RETURN v_actor;
  END IF;
  v_mode := v_actor->>'mode';
  v_buyer := nullif(v_actor->>'buyer_id', '')::uuid;
  v_guest := nullif(v_actor->>'guest_session_id', '')::uuid;
  IF p_lines IS NULL OR jsonb_typeof(p_lines) IS DISTINCT FROM 'array'
     OR jsonb_array_length(p_lines) < 1 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'empty_lines');
  END IF;

  v_idx := 0;
  FOR v_line IN SELECT * FROM jsonb_array_elements(p_lines)
  LOOP
    v_idx := v_idx + 1;
    BEGIN
      PERFORM public.batata_commerce_parse_line_qty(v_line);
    EXCEPTION WHEN OTHERS THEN
      RETURN jsonb_build_object('ok', false, 'error', 'invalid_quantity', 'index', v_idx - 1);
    END;
  END LOOP;

  IF NOT public.batata_shipping_method_is_hand(p_shipping_method) THEN
    v_del_check := public.batata_commerce_validate_delivery(
      p_shipping_method, v_delivery
    );
    IF coalesce((v_del_check->>'ok')::boolean, false) IS NOT TRUE THEN
      RETURN jsonb_build_object(
        'ok', false,
        'error', coalesce(v_del_check->>'error', 'invalid_delivery'),
        'delivery', v_del_check
      );
    END IF;
    v_modality := nullif(trim(coalesce(v_del_check->>'modality', '')), '');
    IF v_modality = 'home' THEN
      v_modality := 'shop_to_home';
    ELSIF v_modality = 'pickup' THEN
      v_modality := 'shop_to_shop';
    ELSIF v_modality = 'hand' THEN
      v_modality := 'hand';
    END IF;
    IF v_modality IS NOT NULL
       AND nullif(trim(coalesce(v_delivery->>'shipping_modality', '')), '') IS NULL THEN
      v_delivery := v_delivery || jsonb_build_object('shipping_modality', v_modality);
    END IF;
    IF v_modality = 'shop_to_home'
       AND nullif(trim(coalesce(v_delivery->>'delivery_point_provider',
                                v_delivery->>'point_provider', '')), '') IS NULL THEN
      v_delivery := v_delivery || jsonb_build_object(
        'delivery_point_provider', 'home',
        'point_provider', 'home'
      );
    END IF;
  END IF;

  BEGIN
    v_ship_cents := public.batata_commerce_quote_shipping_cents(
      p_shipping_method, p_lines, v_delivery
    );
  EXCEPTION WHEN OTHERS THEN
    RETURN jsonb_build_object(
      'ok', false,
      'error', CASE
        WHEN SQLERRM ILIKE '%pickup_point%' THEN 'pickup_point_required'
        WHEN SQLERRM ILIKE '%weight_required%' OR SQLERRM ILIKE '%sem peso%'
          THEN 'weight_required'
        WHEN SQLERRM ILIKE '%modality_method_mismatch%' THEN 'modality_method_mismatch'
        WHEN SQLERRM ILIKE '%missing_modality%' THEN 'missing_modality'
        WHEN SQLERRM ILIKE '%invalid_shipping_method%' THEN 'invalid_shipping_method'
        ELSE 'shipping_quote_failed'
      END,
      'message', left(SQLERRM, 180)
    );
  END;

  v_idx := 0;
  FOR v_line IN SELECT * FROM jsonb_array_elements(p_lines)
  LOOP
    v_idx := v_idx + 1;
    BEGIN
      v_qty := public.batata_commerce_parse_line_qty(v_line);
    EXCEPTION WHEN OTHERS THEN
      RETURN jsonb_build_object('ok', false, 'error', 'invalid_quantity', 'index', v_idx - 1);
    END;
    v_product_id := nullif(trim(coalesce(v_line->>'product_id', '')), '')::uuid;
    v_live_item_id := nullif(trim(coalesce(v_line->>'live_item_id', '')), '')::uuid;
    v_req_id := nullif(trim(coalesce(v_line->>'reservation_request_id', '')), '')::uuid;
    v_offer_id := nullif(trim(coalesce(v_line->>'product_offer_id', '')), '')::uuid;
    IF v_req_id IS NOT NULL THEN
      IF NOT public.batata_commerce_reservation_usable_by_actor(
           v_req_id, v_buyer, v_guest
         ) THEN
        RETURN jsonb_build_object(
          'ok', false,
          'error', 'reservation_not_authorized',
          'reservation_request_id', v_req_id,
          'message', 'reservation_id_alone_does_not_authorize_checkout'
        );
      END IF;
    END IF;
    IF v_product_id IS NULL AND v_live_item_id IS NOT NULL THEN
      SELECT coalesce(product_id, checkout_product_id) INTO v_product_id
      FROM public.live_items WHERE id = v_live_item_id;
    END IF;
    IF v_product_id IS NULL THEN
      v_bag_changed := true;
      v_unavail := v_unavail || jsonb_build_array(jsonb_build_object(
        'index', v_idx - 1, 'reason', 'missing_product',
        'reservation_request_id', v_req_id
      ));
      CONTINUE;
    END IF;
    SELECT seller_id INTO v_pseller FROM public.products WHERE id = v_product_id;
    IF v_seller IS NULL THEN
      v_seller := v_pseller;
    ELSIF v_pseller IS DISTINCT FROM v_seller THEN
      RETURN jsonb_build_object('ok', false, 'error', 'multi_seller_bag');
    END IF;

    SELECT price INTO v_price FROM public.products WHERE id = v_product_id;
    IF (v_price IS NULL OR v_price <= 0) AND v_live_item_id IS NOT NULL THEN
      SELECT price INTO v_price FROM public.live_items WHERE id = v_live_item_id;
    END IF;

    -- Mission 316 G7: accepted offer / offer-hold beats list price.
    v_offer := public.batata_commerce_resolve_offer_unit_cents(
      v_product_id, v_buyer, v_line
    );
    IF coalesce((v_offer->>'ok')::boolean, false) THEN
      v_unit_cents := (v_offer->>'unit_cents')::int;
      v_offer_id := coalesce(
        nullif(v_offer->>'product_offer_id', '')::uuid,
        v_offer_id
      );
      v_price := v_unit_cents::numeric / 100.0;
    END IF;

    IF v_price IS NULL OR v_price <= 0 THEN
      v_bag_changed := true;
      v_unavail := v_unavail || jsonb_build_array(jsonb_build_object(
        'index', v_idx - 1, 'product_id', v_product_id, 'reason', 'missing_price'
      ));
      CONTINUE;
    END IF;
    v_unit_cents := round(v_price * 100)::int;
    v_line_cents := v_unit_cents * v_qty;
    v_avail_req := CASE WHEN v_mode = 'guest' THEN NULL ELSE v_req_id END;

    -- Exclude own unpaid holds so accepted-offer stock is not double-counted.
    v_excl_orders := NULL;
    IF v_buyer IS NOT NULL THEN
      SELECT array_agg(o.id) INTO v_excl_orders
      FROM public.orders o
      WHERE o.buyer_id = v_buyer
        AND o.product_id = v_product_id
        AND lower(trim(coalesce(o.status, ''))) IN (
          'reserva_pendente', 'pendente', 'aguarda_pagamento',
          'aguarda_confirmacao', 'reservado'
        );
    END IF;

    v_check := public.batata_commerce_line_availability(
      v_product_id, v_qty, v_buyer, v_avail_req, v_excl_orders
    );
    IF coalesce((v_check->>'available')::boolean, false) THEN
      v_items_cents := v_items_cents + v_line_cents;
      v_avail := v_avail || jsonb_build_array(jsonb_build_object(
        'index', v_idx - 1,
        'product_id', v_product_id,
        'live_item_id', v_live_item_id,
        'reservation_request_id', v_req_id,
        'product_offer_id', v_offer_id,
        'quantity', v_qty,
        'unit_cents', v_unit_cents,
        'line_cents', v_line_cents,
        'guaranteed', coalesce((v_check->>'guaranteed')::boolean, false)
          AND v_mode = 'authenticated'
      ));
    ELSE
      v_bag_changed := true;
      v_unavail := v_unavail || jsonb_build_array(jsonb_build_object(
        'index', v_idx - 1,
        'product_id', v_product_id,
        'live_item_id', v_live_item_id,
        'reservation_request_id', v_req_id,
        'quantity', v_qty,
        'reason', coalesce(v_check->>'reason', 'unavailable')
      ));
    END IF;
  END LOOP;

  IF jsonb_array_length(v_avail) = 0 THEN
    RETURN jsonb_build_object(
      'ok', true,
      'bag_changed', true,
      'all_unavailable', true,
      'mode', v_mode,
      'available_lines', v_avail,
      'unavailable_lines', v_unavail,
      'seller_id', v_seller,
      'quote', jsonb_build_object(
        'items_cents', 0, 'shipping_cents', 0,
        'protection_fee_cents', 0, 'total_cents', 0
      )
    );
  END IF;
  v_prot_cents := public.batata_commerce_protection_fee_cents(v_items_cents, v_ship_cents);
  v_total_cents := v_items_cents + v_ship_cents + v_prot_cents;
  RETURN jsonb_build_object(
    'ok', true,
    'bag_changed', v_bag_changed,
    'all_unavailable', false,
    'mode', v_mode,
    'available_lines', v_avail,
    'unavailable_lines', v_unavail,
    'seller_id', v_seller,
    'shipping_method', p_shipping_method,
    'quote', jsonb_build_object(
      'items_cents', v_items_cents,
      'shipping_cents', v_ship_cents,
      'protection_fee_cents', v_prot_cents,
      'total_cents', v_total_cents
    )
  );
END;
$function$;

COMMENT ON FUNCTION public.batata_commerce_checkout_revalidate(jsonb, text, uuid, text, jsonb) IS
  'Mission 316 G7/G8: offer unit_cents + exclude own unpaid holds; keep C1-292 qty/delivery.';

-- ---------------------------------------------------------------------------
-- G8 — begin: convert offer hold instead of second INSERT
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.batata_commerce_checkout_begin(p_lines jsonb, p_shipping_method text, p_payment_rail text, p_delivery jsonb DEFAULT '{}'::jsonb, p_live_id uuid DEFAULT NULL::uuid, p_client_idempotency_key text DEFAULT NULL::text, p_confirm_remainder boolean DEFAULT false, p_guest_token text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_actor jsonb;
  v_buyer uuid;
  v_guest uuid;
  v_mode text;
  v_rail text := lower(trim(coalesce(p_payment_rail, '')));
  v_ceiling interval;
  v_attempt public.commerce_checkout_attempts%rowtype;
  v_reval jsonb;
  v_lines jsonb;
  v_line jsonb;
  v_seller uuid;
  v_ship_cents int;
  v_items_cents int := 0;
  v_prot_cents int;
  v_total_cents int;
  v_expires timestamptz;
  v_order_ids uuid[] := array[]::uuid[];
  v_product_ids uuid[] := array[]::uuid[];
  v_pid uuid;
  v_liid uuid;
  v_req_id uuid;
  v_qty int;
  v_unit_cents int;
  v_line_cents int;
  v_check jsonb;
  v_guaranteed boolean;
  v_order_id uuid;
  v_hold_id uuid;
  v_excl_orders uuid[];
  v_pm text;
  v_sync jsonb;
  v_existing uuid;
  v_snap_at timestamptz;
  v_lock_row record;
  v_line_live_id uuid;
  v_idem text := nullif(trim(coalesce(p_client_idempotency_key, '')), '');
  v_gate jsonb;
  v_offer_id uuid;
  v_offer_amount numeric;
begin

  -- ZIP207: begin pode selar checkout_attempt_id / contratos apesar de JWT authenticated
  perform set_config('batata.allow_internal_order_cols', '1', true);

  -- ZIP208C: rejeitar rails externos (APK antiga / PostgREST)
  if lower(trim(coalesce(p_payment_rail, ''))) is distinct from 'stripe' then
    return jsonb_build_object(
      'ok', false,
      'error', 'off_platform_disabled',
      'message', 'Pagamento fora da Fleaber já não está disponível.'
    );
  end if;

v_actor := public.batata_commerce_resolve_checkout_actor(p_guest_token);
  if coalesce((v_actor->>'ok')::boolean, false) is not true then
    return v_actor;
  end if;
  v_mode := v_actor->>'mode';
  v_buyer := nullif(v_actor->>'buyer_id', '')::uuid;
  v_guest := nullif(v_actor->>'guest_session_id', '')::uuid;
  if v_buyer is null and v_guest is null then
    return jsonb_build_object('ok', false, 'error', 'identity_required');
  end if;
  -- Phase 6.5.1: gate on original client lines (before revalidate can alter them)
  for v_line in select * from jsonb_array_elements(coalesce(p_lines, '[]'::jsonb))
  loop
    v_req_id := nullif(trim(coalesce(v_line->>'reservation_request_id', '')), '')::uuid;
    if v_req_id is not null then
      if not public.batata_commerce_reservation_usable_by_actor(
           v_req_id, v_buyer, v_guest
         ) then
        return jsonb_build_object(
          'ok', false,
          'error', 'reservation_not_authorized',
          'reservation_request_id', v_req_id,
          'message', 'reservation_id_alone_does_not_authorize_checkout'
        );
      end if;
    end if;
  end loop;
  if v_rail not in ('stripe', 'off_platform', 'ifthenpay') then
    return jsonb_build_object('ok', false, 'error', 'invalid_payment_rail');
  end if;
  if v_rail = 'ifthenpay' then
    return jsonb_build_object(
      'ok', false,
      'error', 'ifthenpay_integration_pending',
      'message', 'Architecturally prepared; external Ifthenpay integration not enabled'
    );
  end if;
  v_ceiling := case when v_rail = 'off_platform' then interval '15 minutes'
                    when v_rail = 'ifthenpay' then interval '15 minutes'
                    else interval '30 minutes' end;
  if v_idem is not null then
    perform pg_advisory_xact_lock(
      hashtext(
        'uc_checkout_idem:'
        || coalesce(v_buyer::text, '')
        || ':'
        || coalesce(v_guest::text, '')
        || ':'
        || v_idem
      )
    );
  end if;
  if v_idem is not null then
    if v_buyer is not null then
      select id into v_existing
      from public.commerce_checkout_attempts
      where buyer_id = v_buyer
        and client_idempotency_key = v_idem
        and status in ('drafted', 'payment_started_valid', 'payment_processing')
        and expires_at > timezone('utc', now())
      order by created_at desc limit 1;
    else
      select id into v_existing
      from public.commerce_checkout_attempts
      where guest_session_id = v_guest
        and client_idempotency_key = v_idem
        and status in ('drafted', 'payment_started_valid', 'payment_processing')
        and expires_at > timezone('utc', now())
      order by created_at desc limit 1;
    end if;
    if v_existing is not null then
      return public.batata_commerce_checkout_reuse_response(v_existing, v_mode);
    end if;
  end if;
  v_reval := public.batata_commerce_checkout_revalidate(
    p_lines, p_shipping_method, null::uuid, p_guest_token, p_delivery
  );
  if coalesce((v_reval->>'ok')::boolean, false) is not true then
    return v_reval;
  end if;
  if coalesce((v_reval->>'all_unavailable')::boolean, false) then
    return jsonb_build_object('ok', false, 'error', 'all_unavailable', 'revalidation', v_reval);
  end if;
  if coalesce((v_reval->>'bag_changed')::boolean, false)
     and not coalesce(p_confirm_remainder, false) then
    return jsonb_build_object(
      'ok', false,
      'error', 'bag_changed_confirmation_required',
      'revalidation', v_reval
    );
  end if;
  v_lines := v_reval->'available_lines';
  v_seller := nullif(v_reval->>'seller_id', '')::uuid;

  -- C7-F-023/F-007 (ZIP207): férias do seller derivado da revalidação (não p_seller_id)
  if coalesce(auth.role(), '') is distinct from 'service_role'
     and v_seller is not null then
    if exists (
      select 1 from public.profiles pr
      where pr.id = v_seller
        and coalesce(pr.vacation_mode, false) = true
    ) then
      return jsonb_build_object('ok', false, 'error', 'seller_on_vacation');
    end if;
  end if;

  v_ship_cents := coalesce((v_reval->'quote'->>'shipping_cents')::int, 0);
  v_items_cents := coalesce((v_reval->'quote'->>'items_cents')::int, 0);
  v_prot_cents := coalesce((v_reval->'quote'->>'protection_fee_cents')::int, 0);
  v_total_cents := coalesce((v_reval->'quote'->>'total_cents')::int, 0);
  v_expires := timezone('utc', now()) + v_ceiling;
  v_pm := case when v_rail = 'stripe' then 'Pagamento na App'
               else 'Pagamento Direto ao Vendedor (MB WAY/Transf)' end;
  v_sync := public.batata_commerce_checkout_sync_lines_under_locks(
    v_lines, v_buyer, v_guest, p_shipping_method
  );
  if coalesce((v_sync->>'ok')::boolean, false) is not true then
    return jsonb_build_object(
      'ok', false,
      'error', coalesce(v_sync->>'error', 'reservation_lock_sync_failed'),
      'detail', v_sync
    );
  end if;
  v_lines := v_sync->'lines';
  v_items_cents := coalesce((v_sync->>'items_cents')::int, v_items_cents);
  -- ZIP 144.3: portes DPD (peso/produto) — NÃO herdar flat 350¢ do sync legado
  begin
    v_ship_cents := public.batata_commerce_quote_shipping_cents(
      p_shipping_method,
      v_lines,
      p_delivery
    );
  exception when others then
    -- C1 mission · P1-D3-003: fail-closed (nunca herdar sync legado)
    return jsonb_build_object(
      'ok', false,
      'error', 'shipping_quote_failed',
      'message', left(SQLERRM, 180)
    );
  end;

  -- C244 / C243-F-019/020: carrier/DPD must not seal with shipping_cents=0
  -- unless server GUC batata.free_shipping_sealed=1 (never trust client flag).
  if coalesce(v_ship_cents, 0) = 0
     and not public.batata_shipping_method_is_hand(p_shipping_method)
     and coalesce(current_setting('batata.free_shipping_sealed', true), '')
         is distinct from '1'
  then
    return jsonb_build_object(
      'ok', false,
      'error', 'shipping_cents_required',
      'message', 'carrier_shipping_cannot_be_zero'
    );
  end if;

  -- E49: pagamento directo (off_platform) = sem Seguro Fleaber (contrato app B2)
  if v_rail = 'off_platform' then
    v_prot_cents := 0;
  else
    v_prot_cents := public.batata_commerce_protection_fee_cents(
      v_items_cents, v_ship_cents
    );
  end if;
  v_total_cents := v_items_cents + v_ship_cents + v_prot_cents;
  for v_line in select * from jsonb_array_elements(v_lines)
  loop
    v_pid := (v_line->>'product_id')::uuid;
    if v_pid is not null and not (v_pid = any (v_product_ids)) then
      v_product_ids := array_append(v_product_ids, v_pid);
    end if;
  end loop;
  for v_lock_row in select unnest(v_product_ids) as pid order by 1
  loop
    perform pg_advisory_xact_lock(hashtext(v_lock_row.pid::text || ':checkout_stock'));
    perform 1 from public.products p where p.id = v_lock_row.pid for update;
  end loop;
  for v_line in select * from jsonb_array_elements(v_lines)
  loop
    v_pid := (v_line->>'product_id')::uuid;
    begin
      v_qty := public.batata_commerce_parse_line_qty(v_line);
    exception when others then
      raise exception 'invalid_quantity';
    end;
    v_req_id := nullif(v_line->>'reservation_request_id', '')::uuid;
    if v_req_id is not null then
      if not public.batata_commerce_reservation_usable_by_actor(
           v_req_id, v_buyer, v_guest
         ) then
        return jsonb_build_object(
          'ok', false,
          'error', 'reservation_not_authorized',
          'reservation_request_id', v_req_id,
          'message', 'reservation_id_alone_does_not_authorize_checkout'
        );
      end if;
    end if;
    select array_agg(o.id) into v_excl_orders
    from public.orders o
    where o.buyer_id is not distinct from v_buyer
      and o.product_id = v_pid
      and lower(trim(coalesce(o.status, ''))) in (
        'reserva_pendente', 'pendente', 'aguarda_pagamento',
        'aguarda_confirmacao', 'reservado'
      );
    -- C1-296: draft / auto-compra / marketplace-only
    v_gate := public.batata_commerce_product_buyable_gate(
      v_pid, v_buyer, nullif(v_line->>'live_item_id', '')::uuid, v_req_id
    );
    if coalesce((v_gate->>'ok')::boolean, false) is not true then
      return v_gate;
    end if;
    v_check := public.batata_commerce_line_availability(
      v_pid, v_qty, v_buyer, case when v_mode = 'guest' then null else v_req_id end, v_excl_orders
    );
    if not coalesce((v_check->>'available')::boolean, false) then
      return jsonb_build_object(
        'ok', false,
        'error', 'stock_race_lost',
        'product_id', v_pid,
        'revalidation', public.batata_commerce_checkout_revalidate(
    p_lines, p_shipping_method, v_seller, p_guest_token, p_delivery
  )
      );
    end if;
  end loop;
  v_snap_at := case
    when coalesce(nullif(trim(p_delivery->>'line1'), ''), '') <> ''
      or coalesce(nullif(trim(p_delivery->>'recipient_name'), ''), '') <> ''
    then timezone('utc', now())
    else null
  end;
  begin
    insert into public.commerce_checkout_attempts (
      buyer_id, guest_session_id, seller_id, payment_rail, status,
      shipping_method, items_cents, shipping_cents, protection_fee_cents, total_cents,
      live_id, client_idempotency_key, expires_at,
      delivery_recipient_name, delivery_line1, delivery_line2, delivery_postal_code,
      delivery_city, delivery_country, delivery_phone,
      delivery_point_ref, delivery_point_provider, delivery_point_label,
      delivery_snapshot_at
    ) values (
      v_buyer, v_guest, v_seller, v_rail, 'payment_started_valid',
      p_shipping_method, v_items_cents, v_ship_cents, v_prot_cents, v_total_cents,
      p_live_id, v_idem, v_expires,
      nullif(trim(p_delivery->>'recipient_name'), ''),
      nullif(trim(p_delivery->>'line1'), ''),
      nullif(trim(p_delivery->>'line2'), ''),
      nullif(trim(p_delivery->>'postal_code'), ''),
      nullif(trim(p_delivery->>'city'), ''),
      nullif(trim(p_delivery->>'country'), ''),
      nullif(trim(p_delivery->>'phone'), ''),
      nullif(trim(coalesce(nullif(p_delivery->>'delivery_point_ref',''), p_delivery->>'point_ref')), ''),
      case
        when lower(trim(coalesce(nullif(p_delivery->>'delivery_point_provider',''), p_delivery->>'point_provider', ''))) in ('dpd','pickup','pudo','shop_to_shop','s2s')
          then 'dpd_pickup'
        else nullif(trim(coalesce(nullif(p_delivery->>'delivery_point_provider',''), p_delivery->>'point_provider')), '')
      end,
      nullif(trim(coalesce(nullif(p_delivery->>'delivery_point_label',''), p_delivery->>'point_label')), ''),
      v_snap_at
    ) returning * into v_attempt;
  exception when unique_violation then
    if v_buyer is not null then
      select id into v_existing
      from public.commerce_checkout_attempts
      where buyer_id = v_buyer and client_idempotency_key = v_idem
      order by created_at desc limit 1;
    else
      select id into v_existing
      from public.commerce_checkout_attempts
      where guest_session_id = v_guest and client_idempotency_key = v_idem
      order by created_at desc limit 1;
    end if;
    return public.batata_commerce_checkout_reuse_response(v_existing, v_mode);
  end;
  for v_line in select * from jsonb_array_elements(v_lines)
  loop
    v_pid := (v_line->>'product_id')::uuid;
    v_liid := nullif(v_line->>'live_item_id', '')::uuid;
    v_req_id := nullif(v_line->>'reservation_request_id', '')::uuid;
    if v_req_id is not null then
      if not public.batata_commerce_reservation_usable_by_actor(
           v_req_id, v_buyer, v_guest
         ) then
        return jsonb_build_object(
          'ok', false,
          'error', 'reservation_not_authorized',
          'reservation_request_id', v_req_id,
          'message', 'reservation_id_alone_does_not_authorize_checkout'
        );
      end if;
    end if;
    begin
      v_qty := public.batata_commerce_parse_line_qty(v_line);
    exception when others then
      raise exception 'invalid_quantity';
    end;
    v_unit_cents := coalesce((v_line->>'unit_cents')::int, 0);
    v_line_cents := coalesce((v_line->>'line_cents')::int, v_unit_cents * v_qty);
    v_guaranteed := coalesce((v_line->>'guaranteed')::boolean, false) and v_mode = 'authenticated';
    v_line_live_id := p_live_id;
    if v_liid is not null then
      select live_id into v_line_live_id from public.live_items where id = v_liid;
      v_line_live_id := coalesce(v_line_live_id, p_live_id);
    end if;
    -- Mission 316 G7/G8: convert accepted-offer hold instead of double-insert.
    -- Do not SELECT INTO v_offer_id (NOT FOUND would null a line-provided id).
    v_order_id := null;
    v_offer_id := nullif(trim(coalesce(v_line->>'product_offer_id', '')), '')::uuid;
    declare
      v_hold_id uuid;
      v_hold_offer uuid;
    begin
      if v_buyer is not null then
        select o.id, o.product_offer_id
          into v_hold_id, v_hold_offer
        from public.orders o
        where o.buyer_id = v_buyer
          and o.product_id = v_pid
          and o.product_offer_id is not null
          and lower(trim(coalesce(o.status, ''))) in ('reservado', 'reserva_pendente')
          and (v_offer_id is null or o.product_offer_id = v_offer_id)
        order by
          case when lower(trim(coalesce(o.status, ''))) = 'reservado' then 0 else 1 end,
          o.created_at desc nulls last
        limit 1;
        if v_hold_id is not null then
          v_order_id := v_hold_id;
          v_offer_id := coalesce(v_offer_id, v_hold_offer);
        end if;
      end if;
    end;

    if v_order_id is not null then
      -- Prefer sealed offer amount already on the hold / product_offers.
      if v_offer_id is not null then
        select po.amount into v_offer_amount
        from public.product_offers po
        where po.id = v_offer_id
          and lower(trim(coalesce(po.status, ''))) = 'accepted'
          and po.buyer_id is not distinct from v_buyer;
        if v_offer_amount is not null and v_offer_amount > 0 then
          v_unit_cents := round(v_offer_amount * 100)::int;
          v_line_cents := v_unit_cents * v_qty;
        end if;
      end if;

      update public.orders o
      set shipping_method = p_shipping_method,
          payment_method = v_pm,
          status = 'reserva_pendente',
          is_reservation = false,
          quantity = v_qty,
          live_id = coalesce(v_line_live_id, o.live_id),
          live_item_id = coalesce(v_liid, o.live_item_id),
          checkout_attempt_id = v_attempt.id,
          guest_session_id = v_guest,
          price_total = (v_line_cents::numeric / 100.0),
          contract_unit_cents = v_unit_cents,
          contract_qty = v_qty,
          product_offer_id = coalesce(o.product_offer_id, v_offer_id),
          delivery_recipient_name = v_attempt.delivery_recipient_name,
          delivery_line1 = v_attempt.delivery_line1,
          delivery_line2 = v_attempt.delivery_line2,
          delivery_postal_code = v_attempt.delivery_postal_code,
          delivery_city = v_attempt.delivery_city,
          delivery_country = v_attempt.delivery_country,
          delivery_phone = v_attempt.delivery_phone,
          delivery_point_ref = v_attempt.delivery_point_ref,
          delivery_point_provider = v_attempt.delivery_point_provider,
          delivery_point_label = v_attempt.delivery_point_label,
          delivery_snapshot_at = v_attempt.delivery_snapshot_at
      where o.id = v_order_id;
    else
      insert into public.orders (
        product_id, buyer_id, seller_id, price_total, shipping_method, payment_method,
        status, is_reservation, quantity, live_id, live_item_id,
        checkout_attempt_id, guest_session_id,
        delivery_recipient_name, delivery_line1, delivery_line2, delivery_postal_code,
        delivery_city, delivery_country, delivery_phone,
        delivery_point_ref, delivery_point_provider, delivery_point_label,
        delivery_snapshot_at,
        contract_unit_cents, contract_qty, product_offer_id
      ) values (
        v_pid, v_buyer, v_seller,
        (v_line_cents::numeric / 100.0),
        p_shipping_method, v_pm,
        'reserva_pendente', false, v_qty, v_line_live_id, v_liid,
        v_attempt.id, v_guest,
        v_attempt.delivery_recipient_name, v_attempt.delivery_line1, v_attempt.delivery_line2,
        v_attempt.delivery_postal_code, v_attempt.delivery_city, v_attempt.delivery_country,
        v_attempt.delivery_phone, v_attempt.delivery_point_ref, v_attempt.delivery_point_provider,
        v_attempt.delivery_point_label, v_attempt.delivery_snapshot_at,
        v_unit_cents, v_qty, v_offer_id
      ) returning id into v_order_id;
    end if;
    v_order_ids := array_append(v_order_ids, v_order_id);
    insert into public.commerce_checkout_holds (
      attempt_id, buyer_id, guest_session_id, seller_id, product_id, live_item_id,
      reservation_request_id, quantity, covers_guaranteed, status, expires_at
    ) values (
      v_attempt.id, v_buyer, v_guest, v_seller, v_pid, v_liid,
      v_req_id, v_qty, v_guaranteed, 'active', v_expires
    ) returning id into v_hold_id;
    if v_req_id is not null then
      update public.live_reservation_requests lrr
      set notes = trim(both ' |' from (
            coalesce(nullif(trim(lrr.notes), ''), '')
            || case when coalesce(lrr.notes, '') = '' then '' else ' | ' end
            || 'stripe_checkout:' || v_order_id::text
            || ' | checkout_attempt:' || v_attempt.id::text
          )),
          updated_at = timezone('utc', now())
      where lrr.id = v_req_id
        and (
          (v_buyer is not null and lrr.buyer_id = v_buyer)
          or (v_guest is not null and lrr.guest_session_id = v_guest)
        );
    end if;
  end loop;
    -- ZIP 144.3: selar peso + shipping_cents_charged (CPI/settle usam o mesmo selo)
  perform public.batata_commerce_seal_attempt_orders_shipping(v_attempt.id);
update public.commerce_checkout_attempts
  set status = 'payment_processing',
      updated_at = timezone('utc', now())
  where id = v_attempt.id
  returning * into v_attempt;
  return jsonb_build_object(
    'ok', true,
    'mode', v_mode,
    'checkout_attempt_id', v_attempt.id,
    'status', v_attempt.status,
    'items_cents', v_attempt.items_cents,
    'shipping_cents', v_attempt.shipping_cents,
    'protection_fee_cents', v_attempt.protection_fee_cents,
    'total_cents', v_attempt.total_cents,
    'expires_at', v_attempt.expires_at,
    'order_ids', to_jsonb(v_order_ids),
    'payment_rail', v_attempt.payment_rail
  );
end;
$function$;

COMMENT ON FUNCTION public.batata_commerce_checkout_begin(jsonb, text, text, jsonb, uuid, text, boolean, text) IS
  'Mission 316 G7/G8: convert accepted-offer reservado hold; seal contract_unit_cents.';

-- Seal contract on fulfill accepted offer (belt for CPI unitPriceEurForOrder).
CREATE OR REPLACE FUNCTION public.batata_fulfill_accepted_price_offer(p_offer_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_offer public.product_offers%rowtype;
  v_product public.products%rowtype;
  v_order public.orders%rowtype;
  v_existing_id uuid;
  v_expires timestamptz := timezone('utc', now()) + interval '5 days';
  v_avail jsonb;
  v_unit int;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'auth_required');
  end if;
  if p_offer_id is null then
    return jsonb_build_object('ok', false, 'error', 'missing_offer');
  end if;

  select * into v_offer from public.product_offers where id = p_offer_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  if v_uid is distinct from v_offer.buyer_id
     and v_uid is distinct from v_offer.seller_id then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;
  if lower(trim(coalesce(v_offer.status, ''))) is distinct from 'accepted' then
    return jsonb_build_object(
      'ok', false,
      'error', 'offer_not_accepted',
      'status', v_offer.status
    );
  end if;
  if v_offer.expires_at is not null
     and v_offer.expires_at <= timezone('utc', now()) then
    return jsonb_build_object('ok', false, 'error', 'offer_expired');
  end if;
  if v_offer.product_id is null or v_offer.buyer_id is null or v_offer.seller_id is null then
    return jsonb_build_object('ok', false, 'error', 'offer_incomplete');
  end if;
  if coalesce(v_offer.amount, 0) <= 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_amount');
  end if;

  select * into v_product from public.products where id = v_offer.product_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'product_unavailable');
  end if;
  if coalesce(v_product.is_sold, false) then
    return jsonb_build_object('ok', false, 'error', 'product_sold');
  end if;

  v_avail := public.batata_product_checkout_available(v_offer.product_id, null, 1);
  if coalesce((v_avail->>'ok')::boolean, false) is not true then
    -- Own prior unpaid hold for this offer/product is fine — convert below.
    select o.id into v_existing_id
    from public.orders o
    where o.product_id = v_offer.product_id
      and o.buyer_id = v_offer.buyer_id
      and lower(trim(coalesce(o.status, ''))) in ('reserva_pendente', 'reservado')
    order by o.created_at desc nulls last
    limit 1;
    if v_existing_id is null then
      return jsonb_build_object(
        'ok', false,
        'error', 'stock_unavailable',
        'detail', v_avail
      );
    end if;
  end if;

  if v_existing_id is null then
    select o.id into v_existing_id
    from public.orders o
    where o.product_id = v_offer.product_id
      and o.buyer_id = v_offer.buyer_id
      and lower(trim(coalesce(o.status, ''))) in ('reserva_pendente', 'reservado')
    order by o.created_at desc nulls last
    limit 1;
  end if;

  v_unit := greatest(round(v_offer.amount * 100)::int, 1);
  perform set_config('batata.allow_internal_order_cols', '1', true);

  begin
    if v_existing_id is not null then
      update public.orders
      set price_total = v_offer.amount,
          status = 'reservado',
          reservation_expires_at = v_expires,
          is_reservation = true,
          payment_method = 'Proposta de preço aceite',
          product_offer_id = v_offer.id,
          contract_unit_cents = v_unit,
          contract_qty = greatest(coalesce(quantity, 1), 1)
      where id = v_existing_id
      returning * into v_order;
    else
      insert into public.orders (
        product_id, buyer_id, seller_id, price_total, status,
        reservation_expires_at, is_reservation, payment_method, product_offer_id,
        contract_unit_cents, contract_qty, quantity
      ) values (
        v_offer.product_id, v_offer.buyer_id, v_offer.seller_id, v_offer.amount,
        'reservado', v_expires, true, 'Proposta de preço aceite', v_offer.id,
        v_unit, 1, 1
      )
      returning * into v_order;
    end if;
  exception
    when sqlstate '23514' then
      return jsonb_build_object(
        'ok', false,
        'error', 'stock_unavailable',
        'detail', SQLERRM
      );
  end;

  update public.product_offers po
  set status = 'superseded',
      responded_at = timezone('utc', now())
  where po.product_id = v_offer.product_id
    and po.id is distinct from v_offer.id
    and lower(trim(coalesce(po.status, ''))) = 'pending';

  return jsonb_build_object(
    'ok', true,
    'order_id', v_order.id,
    'status', v_order.status,
    'product_offer_id', v_offer.id,
    'contract_unit_cents', v_unit,
    'reused', v_existing_id is not null
  );
end;
$function$;

REVOKE ALL ON FUNCTION public.batata_fulfill_accepted_price_offer(uuid)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.batata_fulfill_accepted_price_offer(uuid)
  TO authenticated, service_role;

NOTIFY pgrst, 'reload schema';
