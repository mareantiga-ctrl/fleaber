-- Mission 320 / LM-01617 — status chat cards must bind to THIS order's chat.
-- Prior: newest chat by buyer+seller+product_id (LIMIT 1) polluted rebuy threads.
-- Prefer chat that already carries a message for NEW.id (seguro_fleaber_paid etc.).

CREATE OR REPLACE FUNCTION public.batata_orders_ensure_status_chat_card()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_new text := lower(trim(coalesce(NEW.status::text, '')));
  v_old text := lower(trim(coalesce(OLD.status::text, '')));
  v_kind text;
  v_chat_id uuid;
  v_text text;
  v_exists boolean;
  v_preview text;
BEGIN
  IF TG_OP <> 'UPDATE' THEN
    RETURN NEW;
  END IF;
  IF v_new = v_old THEN
    RETURN NEW;
  END IF;

  IF v_new = 'enviado' THEN
    v_kind := 'reservation_order_shipped';
    v_preview := 'Encomenda enviada';
  ELSIF v_new IN ('entregue', 'recebido', 'concluido', 'concluído') THEN
    v_kind := 'reservation_order_completed';
    v_preview := 'Encomenda concluída';
  ELSE
    RETURN NEW;
  END IF;

  IF NEW.buyer_id IS NULL OR NEW.seller_id IS NULL THEN
    RETURN NEW;
  END IF;

  -- 1) Chat that already has a message for THIS order_id (pago receipt / prior cards).
  SELECT cm.chat_id INTO v_chat_id
  FROM public.chat_messages cm
  WHERE cm.text LIKE '%' || NEW.id::text || '%'
    AND (
      (cm.sender_id = NEW.buyer_id AND cm.receiver_id = NEW.seller_id)
      OR (cm.sender_id = NEW.seller_id AND cm.receiver_id = NEW.buyer_id)
    )
  ORDER BY cm.created_at DESC NULLS LAST
  LIMIT 1;

  -- 2) Fallback: pair + product, but only a chat that has seguro_fleaber_paid for this order.
  IF v_chat_id IS NULL AND NEW.product_id IS NOT NULL THEN
    SELECT c.id INTO v_chat_id
    FROM public.chats c
    WHERE c.product_id = NEW.product_id
      AND (
        (c.user_a = NEW.buyer_id AND c.user_b = NEW.seller_id)
        OR (c.user_a = NEW.seller_id AND c.user_b = NEW.buyer_id)
      )
      AND EXISTS (
        SELECT 1
        FROM public.chat_messages cm
        WHERE cm.chat_id = c.id
          AND cm.text LIKE '%' || NEW.id::text || '%'
          AND cm.text LIKE '%seguro_fleaber_paid%'
      )
    ORDER BY c.last_message_time DESC NULLS LAST, c.created_at DESC
    LIMIT 1;
  END IF;

  -- 3) Last resort: newest pair+product chat (legacy). Still better than pair-only
  -- when product_id is set; skip inventing a random pair chat without product.
  IF v_chat_id IS NULL AND NEW.product_id IS NOT NULL THEN
    SELECT c.id INTO v_chat_id
    FROM public.chats c
    WHERE c.product_id = NEW.product_id
      AND (
        (c.user_a = NEW.buyer_id AND c.user_b = NEW.seller_id)
        OR (c.user_a = NEW.seller_id AND c.user_b = NEW.buyer_id)
      )
    ORDER BY c.last_message_time DESC NULLS LAST, c.created_at DESC
    LIMIT 1;
  END IF;

  IF v_chat_id IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT EXISTS (
    SELECT 1
    FROM public.chat_messages cm
    WHERE cm.chat_id = v_chat_id
      AND cm.text LIKE '%"kind":"' || v_kind || '"%'
      AND cm.text LIKE '%' || NEW.id::text || '%'
  ) INTO v_exists;

  IF v_exists THEN
    RETURN NEW;
  END IF;

  v_text := 'FLEABER_JSON_V1:' || json_build_object(
    'kind', v_kind,
    'order_id', NEW.id,
    'bundle_id', NEW.bundle_id,
    'status', v_new,
    'v', 1
  )::text;

  INSERT INTO public.chat_messages (
    sender_id, receiver_id, chat_id, text, is_read, is_reservation
  ) VALUES (
    NEW.seller_id, NEW.buyer_id, v_chat_id, v_text, false, true
  );

  IF NOT public.batata_chat_client_notes_allowed(v_preview) THEN
    v_preview := 'encomenda';
  END IF;

  UPDATE public.chats
  SET last_message = v_preview,
      last_message_time = now()
  WHERE id = v_chat_id;

  RETURN NEW;
END;
$$;

COMMENT ON FUNCTION public.batata_orders_ensure_status_chat_card() IS
  'Mission 320 / LM-01617: enviado/concluido cards prefer chat bound to order_id.';
