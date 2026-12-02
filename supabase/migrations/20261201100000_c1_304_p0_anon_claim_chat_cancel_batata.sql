-- C1-304 P0: ficha anónima, hand chat preview, cancel unpaid CS clear
-- Structural fixes (not symptom patches).

-- ---------------------------------------------------------------------------
-- F-A3-303-HUB-PRODUCT-NOT-FOUND-ANON
-- products_admin_all (roles=public) avalia batata_is_admin() em todo SELECT.
-- Anon sem EXECUTE → "permission denied for function" → ficha vazia.
-- Função SECURITY DEFINER; auth.uid() null → false. Seguro conceder EXECUTE.
-- ---------------------------------------------------------------------------
GRANT EXECUTE ON FUNCTION public.batata_is_admin() TO anon;
GRANT EXECUTE ON FUNCTION public.batata_is_admin() TO authenticated;

-- ---------------------------------------------------------------------------
-- F-A1-303-HAND-CHAT-TRIGGER
-- Preview forged = qualquer texto fora da allowlist (prod).
-- Trigger 302 escrevia 'Encomenda enviada' / 'Encomenda concluída' → 42501.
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
      'cancelamento aceite',
      'cancelamento recusado',
      'nova mensagem',
      'mensagem',
      'proposta',
      'nova proposta',
      'reserva',
      'encomenda',
      'encomenda enviada',
      'encomenda concluída',
      'encomenda concluida',
      'artigo enviado',
      'foto',
      'imagem'
    );
$function$;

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

  -- Só preview allowlisted (nunca texto forjado de pagamento).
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
  'C1-304: cartão chat enviado/entregue/concluido + preview allowlisted.';

-- ---------------------------------------------------------------------------
-- F-A2-303-CANCEL-PATCH-CS
-- JWT não pode nullar stripe_checkout_session_id (money immutable).
-- RPC DEFINER + GUC limpa CS ao cancelar unpaid; Edge expire continua para cs_.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.batata_commerce_cancel_unpaid_order(
  p_order_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_row public.orders%ROWTYPE;
  v_st text;
  v_prior_cs text;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'auth_required');
  END IF;
  IF p_order_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'missing_order_id');
  END IF;

  SELECT * INTO v_row FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'order_not_found');
  END IF;

  IF v_row.buyer_id IS DISTINCT FROM v_uid
     AND v_row.seller_id IS DISTINCT FROM v_uid THEN
    RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
  END IF;

  v_st := lower(trim(coalesce(v_row.status, '')));
  IF v_st IN (
    'cancelado', 'cancelada', 'cancelled', 'canceled', 'cancelado_reembolsado'
  ) THEN
    RETURN jsonb_build_object(
      'ok', true,
      'already_cancelled', true,
      'prior_cs', nullif(trim(coalesce(v_row.stripe_checkout_session_id, '')), '')
    );
  END IF;

  -- Só unpaid / pré-pago sem captura
  IF v_st NOT IN (
    'reserva_pendente', 'reservado', 'pendente', 'aguarda_confirmacao'
  ) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_unpaid', 'status', v_st);
  END IF;

  IF coalesce(v_row.amount_paid_cents, 0) > 0
     OR nullif(trim(coalesce(v_row.stripe_payment_intent_id, '')), '') IS NOT NULL
     OR nullif(trim(coalesce(v_row.stripe_refund_id, '')), '') IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'has_payment_authority');
  END IF;

  v_prior_cs := nullif(trim(coalesce(v_row.stripe_checkout_session_id, '')), '');

  PERFORM set_config('batata.allow_internal_order_cols', '1', true);
  UPDATE public.orders
  SET status = 'cancelado',
      stripe_checkout_session_id = null
  WHERE id = p_order_id;

  RETURN jsonb_build_object(
    'ok', true,
    'order_id', p_order_id,
    'prior_cs', v_prior_cs
  );
END;
$$;

REVOKE ALL ON FUNCTION public.batata_commerce_cancel_unpaid_order(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.batata_commerce_cancel_unpaid_order(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.batata_commerce_cancel_unpaid_order(uuid) TO service_role;

COMMENT ON FUNCTION public.batata_commerce_cancel_unpaid_order(uuid) IS
  'C1-304: cancela unpaid + limpa CS/claiming via GUC (evita money immutable JWT).';
