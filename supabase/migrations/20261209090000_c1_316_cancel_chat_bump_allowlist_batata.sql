-- Mission 316 G10/G11 (LM-01599 / LM-01600):
-- 1) Allowlist preview «pedido cancelado» for inbox bump
-- 2) batata_orders_post_cancel_chat updates chats.last_message(_time)
--    so seller Mensagens sorts the thread to the top on cancel.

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
  v_preview text := 'pedido cancelado';
  v_seller uuid := new.seller_id;
BEGIN
  IF v_old = v_new THEN
    RETURN new;
  END IF;
  IF v_new NOT IN ('cancelado', 'cancelled', 'canceled', 'cancelada') THEN
    RETURN new;
  END IF;
  -- Paid cancels use other chat cards; this marker is for unpaid cancel notices.
  IF coalesce(new.amount_paid_cents, 0) > 0 THEN
    RETURN new;
  END IF;
  IF new.buyer_id IS NULL OR v_seller IS NULL THEN
    RETURN new;
  END IF;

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

  v_text := 'Fleaber · sistema — Pedido cancelado. [[fleaber_order_cancel:' ||
    new.id::text || ']]';

  IF EXISTS (
    SELECT 1 FROM public.chat_messages m
    WHERE m.chat_id = v_chat_id
      AND m.text LIKE '%fleaber_order_cancel:' || new.id::text || '%'
  ) THEN
    -- Still bump inbox if message already exists (idempotent re-entry).
    IF NOT public.batata_chat_client_notes_allowed(v_preview) THEN
      v_preview := 'encomenda';
    END IF;
    UPDATE public.chats
    SET last_message = v_preview,
        last_message_time = timezone('utc', now())
    WHERE id = v_chat_id;
    RETURN new;
  END IF;

  INSERT INTO public.chat_messages (
    chat_id, sender_id, receiver_id, text, is_reservation
  ) VALUES (
    v_chat_id,
    v_seller,
    new.buyer_id,
    v_text,
    false
  );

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
  'C1-316 G10/G11: unpaid cancel system DM + inbox last_message bump.';
