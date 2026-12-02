-- C1-294f: jsonb::text tem espaços ("kind": "x"); o LIKE antigo sem espaços
-- falhava → 2.º settle (webhook+app) inseria 2.º card «comprado».

CREATE OR REPLACE FUNCTION public.batata_ensure_seguro_fleaber_paid_message(
  p_order_id uuid,
  p_buyer_id uuid,
  p_seller_id uuid,
  p_product_id uuid,
  p_chat_id uuid DEFAULT NULL,
  p_total_eur numeric DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_role text := coalesce(auth.role(), '');
  v_uid uuid := auth.uid();
  v_chat_id uuid;
  v_msg_id bigint;
  v_text text;
  v_existing_chat uuid;
  v_existing_msg bigint;
  v_oid text := p_order_id::text;
BEGIN
  IF p_order_id IS NULL OR p_buyer_id IS NULL OR p_seller_id IS NULL OR p_product_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'missing_args');
  END IF;
  IF v_role IS DISTINCT FROM 'service_role'
     AND coalesce(current_setting('request.jwt.claim.role', true), '')
         IS DISTINCT FROM 'service_role'
     AND v_uid IS DISTINCT FROM p_buyer_id
     AND current_user NOT IN ('postgres', 'supabase_admin') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtextextended('seguro_paid:' || v_oid, 0)
  );

  -- Aceitar JSON com ou sem espaços após ':' (jsonb::text vs encode Dart).
  SELECT cm.id, cm.chat_id
    INTO v_existing_msg, v_existing_chat
  FROM public.chat_messages cm
  WHERE cm.text LIKE '%seguro_fleaber_paid%'
    AND cm.text LIKE ('%' || v_oid || '%')
  ORDER BY cm.created_at ASC, cm.id ASC
  LIMIT 1;

  IF v_existing_chat IS NOT NULL THEN
    DELETE FROM public.chat_messages cm
    WHERE cm.text LIKE '%seguro_fleaber_paid%'
      AND cm.text LIKE ('%' || v_oid || '%')
      AND cm.id IS DISTINCT FROM v_existing_msg;

    UPDATE public.chats
    SET last_message = 'Compra paga pelo Seguro Fleaber',
        last_message_time = timezone('utc', now())
    WHERE id = v_existing_chat;

    RETURN jsonb_build_object(
      'ok', true,
      'chat_id', v_existing_chat,
      'message_id', v_existing_msg,
      'reused', true
    );
  END IF;

  v_chat_id := p_chat_id;
  IF v_chat_id IS NULL THEN
    INSERT INTO public.chats (user_a, user_b, product_id)
    VALUES (p_buyer_id, p_seller_id, p_product_id)
    RETURNING id INTO v_chat_id;
  END IF;

  -- Formato compacto estável (igual ao cliente Dart).
  v_text := 'FLEABER_JSON_V1:{"kind":"seguro_fleaber_paid","order_id":"'
    || v_oid
    || '","total":'
    || CASE WHEN p_total_eur IS NULL THEN 'null' ELSE trim(to_char(p_total_eur, 'FM999999990.099999999')) END
    || ',"v":1}';

  INSERT INTO public.chat_messages (
    sender_id, receiver_id, chat_id, text, is_read, is_reservation
  ) VALUES (
    p_buyer_id, p_seller_id, v_chat_id, v_text, false, true
  ) RETURNING id INTO v_msg_id;

  UPDATE public.chats
  SET last_message = 'Compra paga pelo Seguro Fleaber',
      last_message_time = timezone('utc', now())
  WHERE id = v_chat_id;

  RETURN jsonb_build_object(
    'ok', true,
    'chat_id', v_chat_id,
    'message_id', v_msg_id,
    'reused', false
  );
END;
$$;

REVOKE ALL ON FUNCTION public.batata_ensure_seguro_fleaber_paid_message(uuid, uuid, uuid, uuid, uuid, numeric)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.batata_ensure_seguro_fleaber_paid_message(uuid, uuid, uuid, uuid, uuid, numeric)
  TO service_role, authenticated;
