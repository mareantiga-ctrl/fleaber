-- C1-302 / F-A3-3011-STATUS-CONCLUIDA-PREMATURA
-- Ao mudar status → enviado / entregue / concluido, inserir cartão de
-- timeline no chat do par (se ainda não existir). Sem mexer na carteira.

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
BEGIN
  IF TG_OP <> 'UPDATE' THEN
    RETURN NEW;
  END IF;
  IF v_new = v_old THEN
    RETURN NEW;
  END IF;

  IF v_new = 'enviado' THEN
    v_kind := 'reservation_order_shipped';
  ELSIF v_new IN ('entregue', 'recebido', 'concluido', 'concluído') THEN
    v_kind := 'reservation_order_completed';
  ELSE
    RETURN NEW;
  END IF;

  IF NEW.buyer_id IS NULL OR NEW.seller_id IS NULL THEN
    RETURN NEW;
  END IF;

  -- Chat do par (+ product quando existir).
  IF NEW.product_id IS NOT NULL THEN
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
    SELECT c.id INTO v_chat_id
    FROM public.chats c
    WHERE (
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

  UPDATE public.chats
  SET last_message = CASE
        WHEN v_kind = 'reservation_order_shipped' THEN 'Encomenda enviada'
        ELSE 'Encomenda concluída'
      END,
      last_message_time = now()
  WHERE id = v_chat_id;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_batata_orders_ensure_status_chat_card ON public.orders;
CREATE TRIGGER trg_batata_orders_ensure_status_chat_card
  AFTER UPDATE OF status ON public.orders
  FOR EACH ROW
  EXECUTE FUNCTION public.batata_orders_ensure_status_chat_card();

COMMENT ON FUNCTION public.batata_orders_ensure_status_chat_card() IS
  'C1-302: cartão chat ao avançar enviado/entregue/concluido (idempotente por order_id).';
