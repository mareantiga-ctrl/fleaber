-- C1-294e: holds pagos «pago» não bloqueiam stock; card «compra paga» 1× por encomenda.

-- 1) held_qty: ignorar holds cujo attempt já tem encomenda liquidada / stock aplicado.
CREATE OR REPLACE FUNCTION public.batata_product_held_qty(
  p_product_id uuid,
  p_exclude_order_id uuid DEFAULT NULL::uuid,
  p_exclude_order_ids uuid[] DEFAULT NULL::uuid[]
)
RETURNS integer
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  v_held int := 0;
  v_live int := 0;
  v_raffle int := 0;
  v_tech int := 0;
  v_pending_ttl interval := interval '90 minutes';
begin
  if p_product_id is null then
    return 0;
  end if;

  select coalesce(sum(greatest(coalesce(o.quantity, 1), 1)), 0)::int
    into v_held
  from public.orders o
  where o.product_id = p_product_id
    and (p_exclude_order_id is null or o.id is distinct from p_exclude_order_id)
    and (
      p_exclude_order_ids is null
      or cardinality(p_exclude_order_ids) = 0
      or not (o.id = any (p_exclude_order_ids))
    )
    and coalesce(o.status, '') not in (
      'cancelado', 'cancelled', 'rejected', 'expired', 'cancelado_reembolsado'
    )
    and (
      public.batata_order_status_holds_product_qty(o.status)
      or lower(trim(coalesce(o.status, ''))) = 'premio_rifa'
    )
    and (
      lower(trim(coalesce(o.status, ''))) in (
        'reservado', 'aguarda_confirmacao', 'aguarda_pagamento', 'premio_rifa'
      )
      or (
        lower(trim(coalesce(o.status, ''))) in ('reserva_pendente', 'pendente')
        and o.created_at > (timezone('utc', now()) - v_pending_ttl)
        and o.checkout_attempt_id is null
      )
    );

  select coalesce(sum(greatest(coalesce(r.requested_qty, 1), 1)), 0)::int
    into v_live
  from public.live_reservation_requests r
  join public.live_items li on li.id = r.live_item_id
  where r.status = 'accepted'
    and coalesce(li.product_id, li.checkout_product_id) = p_product_id
    and not exists (
      select 1 from public.orders o
      where o.buyer_id = r.buyer_id
        and (
          public.batata_order_status_is_sold_fulfilled(o.status)
          or coalesce(o.stock_units_applied, 0) > 0
        )
        and (
          o.live_item_id = r.live_item_id
          or exists (
            select 1 from public.commerce_checkout_holds h
            where h.reservation_request_id = r.id
              and h.attempt_id is not null
              and h.attempt_id = o.checkout_attempt_id
          )
        )
    );

  select coalesce(count(*)::int, 0)
    into v_raffle
  from public.live_raffle_winners w
  join public.live_raffles rf on rf.id = w.raffle_id
  join public.live_items li on li.id = rf.live_item_id
  where coalesce(li.product_id, li.checkout_product_id) = p_product_id
    and lower(trim(coalesce(rf.status, ''))) = 'drawn'
    and not exists (
      select 1 from public.orders o
      where o.live_raffle_id = rf.id
        and o.buyer_id = w.user_id
        and lower(trim(coalesce(o.status, ''))) in (
          'premio_rifa', 'pago', 'enviado', 'entregue', 'concluido',
          'aguarda_pagamento', 'aguarda_confirmacao', 'reservado'
        )
    );

  -- ZIP246 + C1-294e: hold activo só conta se o attempt AINDA não liquidou stock.
  select coalesce(sum(h.quantity), 0)::int
    into v_tech
  from public.commerce_checkout_holds h
  where h.product_id = p_product_id
    and h.status = 'active'
    and h.released_at is null
    and h.covers_guaranteed = false
    and h.expires_at > timezone('utc', now())
    and not exists (
      select 1
      from public.orders o
      where o.checkout_attempt_id = h.attempt_id
        and (
          coalesce(o.stock_units_applied, 0) > 0
          or lower(trim(coalesce(o.status, ''))) in (
            'pago', 'enviado', 'entregue', 'concluido', 'cancelado_reembolsado'
          )
        )
    );

  return v_held + v_live + v_raffle + v_tech;
end;
$function$;

-- 2) Trigger: ao liquidar encomenda, consumir hold do attempt.
CREATE OR REPLACE FUNCTION public.trg_batata_consume_holds_on_order_pago()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  IF NEW.checkout_attempt_id IS NULL THEN
    RETURN NEW;
  END IF;
  IF (
       coalesce(NEW.stock_units_applied, 0) > 0
       OR lower(trim(coalesce(NEW.status, ''))) IN (
         'pago', 'enviado', 'entregue', 'concluido'
       )
     )
     AND (
       coalesce(OLD.stock_units_applied, 0) = 0
       OR lower(trim(coalesce(OLD.status, ''))) IS DISTINCT FROM
          lower(trim(coalesce(NEW.status, '')))
     )
  THEN
    UPDATE public.commerce_checkout_holds h
    SET status = 'consumed',
        consumed_at = coalesce(h.consumed_at, timezone('utc', now())),
        released_at = coalesce(h.released_at, timezone('utc', now()))
    WHERE h.attempt_id = NEW.checkout_attempt_id
      AND h.status = 'active'
      AND h.released_at IS NULL;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_batata_consume_holds_on_order_pago ON public.orders;
CREATE TRIGGER trg_batata_consume_holds_on_order_pago
  AFTER UPDATE OF status, stock_units_applied ON public.orders
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_batata_consume_holds_on_order_pago();

-- 3) Mensagem «compra paga» idempotente (advisory lock).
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
BEGIN
  IF p_order_id IS NULL OR p_buyer_id IS NULL OR p_seller_id IS NULL OR p_product_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'missing_args');
  END IF;
  IF v_role IS DISTINCT FROM 'service_role' AND v_uid IS DISTINCT FROM p_buyer_id THEN
    RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtextextended('seguro_paid:' || p_order_id::text, 0)
  );

  SELECT cm.id, cm.chat_id
    INTO v_existing_msg, v_existing_chat
  FROM public.chat_messages cm
  WHERE cm.text LIKE '%"kind":"seguro_fleaber_paid"%'
    AND cm.text LIKE ('%"order_id":"' || p_order_id::text || '"%')
  ORDER BY cm.created_at ASC, cm.id ASC
  LIMIT 1;

  IF v_existing_chat IS NOT NULL THEN
    -- Hygiene: apagar duplicados da mesma encomenda.
    DELETE FROM public.chat_messages cm
    WHERE cm.text LIKE '%"kind":"seguro_fleaber_paid"%'
      AND cm.text LIKE ('%"order_id":"' || p_order_id::text || '"%')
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

  v_text := 'FLEABER_JSON_V1:' || jsonb_build_object(
    'kind', 'seguro_fleaber_paid',
    'order_id', p_order_id,
    'total', p_total_eur,
    'v', 1
  )::text;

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
