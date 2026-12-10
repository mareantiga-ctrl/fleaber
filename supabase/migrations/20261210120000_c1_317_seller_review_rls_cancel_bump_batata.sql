-- Mission 317 P1 (LM-01601 / LM-01600 / LM-01605):
-- 1) G15 bounce: trigger seller branch alone is insufficient — RLS
--    reviews_insert_buyer_own_order still requires o.buyer_id = auth.uid().
-- 2) Cancel inbox bump must run for paid + unpaid cancels (allowlisted preview).
-- 3) Re-assert allowlist phrases used by App cancel / accept paths.

-- ---------------------------------------------------------------------------
-- LM-01601 — INSERT policy: buyer OR seller JWT party on concluded order
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS "reviews_insert_buyer_own_order" ON public.reviews;
DROP POLICY IF EXISTS "reviews_insert_party_own_order" ON public.reviews;

CREATE POLICY "reviews_insert_party_own_order"
  ON public.reviews
  FOR INSERT
  TO authenticated
  WITH CHECK (
    auth.uid() IS NOT NULL
    AND buyer_id = auth.uid() -- author column (Flutter contract)
    AND order_id IS NOT NULL
    AND EXISTS (
      SELECT 1
      FROM public.orders o
      WHERE o.id = reviews.order_id
        AND lower(coalesce(o.status, '')) IN ('concluido', 'entregue')
        AND (
          (
            o.buyer_id = auth.uid()
            AND lower(trim(coalesce(reviews.author_role, ''))) IN (
              'comprador', 'buyer', ''
            )
          )
          OR (
            o.seller_id = auth.uid()
            AND lower(trim(coalesce(reviews.author_role, ''))) IN (
              'vendedor', 'seller'
            )
          )
        )
    )
  );

COMMENT ON POLICY "reviews_insert_party_own_order" ON public.reviews IS
  'Mission 317: JWT buyer→seller OR seller→buyer review insert; parties only.';

-- Keep guard seller branch (idempotent re-apply of 316 G15 body).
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
  'Mission 317: JWT buyer→seller OR seller→buyer review; paired with reviews_insert_party_own_order RLS.';

-- ---------------------------------------------------------------------------
-- LM-01600 / LM-01605 — allowlist + cancel bump (paid + unpaid)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.batata_chat_client_notes_allowed(p_text text)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
AS $function$
  SELECT
    length(trim(coalesce(p_text, ''))) = 0
    OR lower(trim(p_text)) IN (
      'stripe_paid_direct',
      'ok',
      'paguei',
      'pago',
      'comprovativo',
      'comprovativo anexo',
      'obrigado',
      'ja enviei',
      'já enviei',
      'segue o comprovativo anexo por favor',
      'pedido de cancelamento',
      'pedido cancelado',
      'compra cancelada',
      'cancelamento aceite',
      'cancelamento recusado',
      'nova mensagem',
      'mensagem',
      'proposta',
      'nova proposta',
      'proposta aceite',
      'proposta recusada',
      'reserva',
      'reserva cancelada',
      'reserva aceite',
      'reserva recusada',
      'reserva do conjunto cancelada',
      'encomenda',
      'encomenda enviada',
      'encomenda concluída',
      'encomenda concluida',
      'artigo enviado',
      'em trânsito',
      'em transito',
      'disponível no ponto',
      'disponivel no ponto',
      'aceitação dpd',
      'aceitacao dpd',
      'entrega em mão confirmada',
      'entrega em mao confirmada',
      'prémio da rifa · entrega em mão combinada',
      'premio da rifa · entrega em mao combinada',
      'pagamento confirmado',
      'dados de pagamento',
      'foto',
      'imagem'
    );
$function$;

CREATE OR REPLACE FUNCTION public.batata_orders_post_cancel_chat()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_chat_id uuid;
  v_old text := lower(trim(coalesce(old.status, '')));
  v_new text := lower(trim(coalesce(new.status, '')));
  v_text text;
  v_preview text;
  v_seller uuid := new.seller_id;
  v_paid boolean := coalesce(new.amount_paid_cents, 0) > 0;
BEGIN
  IF v_old = v_new THEN
    RETURN new;
  END IF;
  IF v_new NOT IN ('cancelado', 'cancelled', 'canceled', 'cancelada') THEN
    RETURN new;
  END IF;
  IF new.buyer_id IS NULL OR v_seller IS NULL THEN
    RETURN new;
  END IF;

  -- Paid cancels: bump inbox only (client already writes cancel_request_outcome).
  -- Unpaid: system DM marker + bump (G10/G11).
  v_preview := CASE WHEN v_paid THEN 'compra cancelada' ELSE 'pedido cancelado' END;

  SELECT c.id INTO v_chat_id
  FROM public.chats c
  WHERE c.product_id IS NOT DISTINCT FROM new.product_id
    AND (
      (c.user_a = new.buyer_id AND c.user_b = v_seller)
      OR (c.user_b = new.buyer_id AND c.user_a = v_seller)
    )
  ORDER BY c.last_message_time DESC NULLS LAST, c.created_at DESC
  LIMIT 1;

  IF v_chat_id IS NULL THEN
    SELECT c.id INTO v_chat_id
    FROM public.chats c
    WHERE (
      (c.user_a = new.buyer_id AND c.user_b = v_seller)
      OR (c.user_a = v_seller AND c.user_b = new.buyer_id)
    )
    ORDER BY c.last_message_time DESC NULLS LAST, c.created_at DESC
    LIMIT 1;
  END IF;

  IF v_chat_id IS NULL THEN
    RETURN new;
  END IF;

  IF NOT v_paid THEN
    v_text := 'Fleaber · sistema — Pedido cancelado. [[fleaber_order_cancel:' ||
      new.id::text || ']]';

    IF NOT EXISTS (
      SELECT 1 FROM public.chat_messages m
      WHERE m.chat_id = v_chat_id
        AND m.text LIKE '%fleaber_order_cancel:' || new.id::text || '%'
    ) THEN
      INSERT INTO public.chat_messages (
        chat_id, sender_id, receiver_id, text, is_reservation
      ) VALUES (
        v_chat_id,
        v_seller,
        new.buyer_id,
        v_text,
        false
      );
    END IF;
  END IF;

  IF NOT public.batata_chat_client_notes_allowed(v_preview) THEN
    v_preview := 'encomenda';
  END IF;

  UPDATE public.chats
  SET last_message = v_preview,
      last_message_time = timezone('utc', now())
  WHERE id = v_chat_id;

  RETURN new;
EXCEPTION WHEN others THEN
  RETURN new;
END;
$$;

DROP TRIGGER IF EXISTS trg_batata_orders_post_cancel_chat ON public.orders;
CREATE TRIGGER trg_batata_orders_post_cancel_chat
  AFTER UPDATE OF status ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public.batata_orders_post_cancel_chat();

COMMENT ON FUNCTION public.batata_orders_post_cancel_chat() IS
  'C1-317: cancel → allowlisted chats.last_message(_time) bump (paid+unpaid); unpaid also inserts G10 marker.';

NOTIFY pgrst, 'reload schema';
