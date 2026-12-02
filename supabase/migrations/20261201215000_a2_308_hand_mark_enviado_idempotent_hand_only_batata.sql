-- A2-308 / Hand: batata_seller_mark_hand_enviado
--  1) Idempotencia real: 2.a chamada com status ja 'enviado' devolve ok+duplicate
--     (antes: o ramo "Idempotente" era inalcancavel porque 'enviado' nao estava na allowlist
--      de status -> devolvia invalid_status e o UI bloqueava re-tentativa/cartao do chat).
--  2) Gate de entrega em mao: usa batata_shipping_method_is_hand (+ levantamento/pickup em pessoa)
--     em vez de LIKE '%pickup%' / '%mao%' (que apanhava 'dpd_pickup' = ponto DPD, transportadora).
--     Defesa em profundidade: o trigger batata_orders_guard_paid_status ja bloqueava dpd_pickup
--     (order_ship_requires_carrier_accept) — agora o RPC devolve not_hand_delivery limpo.
--  Nao muda: seller_only, status de origem permitidos, GUCs, sem tocar em dinheiro/stock.

CREATE OR REPLACE FUNCTION public.batata_seller_mark_hand_enviado(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_ord public.orders%rowtype;
  v_ship text;
  v_is_hand boolean;
begin
  if p_order_id is null then
    return jsonb_build_object('ok', false, 'error', 'missing_order');
  end if;

  select * into v_ord from public.orders where id = p_order_id for update;
  if v_ord.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;

  if v_role is distinct from 'service_role' then
    if v_uid is null then
      return jsonb_build_object('ok', false, 'error', 'not_authenticated');
    end if;
    if v_uid is distinct from v_ord.seller_id then
      return jsonb_build_object('ok', false, 'error', 'seller_only');
    end if;
  end if;

  v_ship := lower(trim(coalesce(v_ord.shipping_method, '')));
  v_is_hand := public.batata_shipping_method_is_hand(v_ord.shipping_method)
    or v_ship in (
      'pickup', 'levantamento',
      'levantamento em mao', 'levantamento em mão'
    );
  if not v_is_hand then
    return jsonb_build_object(
      'ok', false,
      'error', 'not_hand_delivery',
      'shipping_method', v_ord.shipping_method
    );
  end if;

  -- Idempotente (antes da allowlist de status).
  if lower(trim(coalesce(v_ord.status, ''))) = 'enviado' then
    return jsonb_build_object(
      'ok', true,
      'order_id', v_ord.id,
      'status', v_ord.status,
      'shipped_at', v_ord.shipped_at,
      'duplicate', true
    );
  end if;

  if lower(trim(coalesce(v_ord.status, ''))) not in (
    'pago', 'paid', 'aguarda_envio', 'em_preparacao', 'preparacao'
  ) then
    return jsonb_build_object(
      'ok', false,
      'error', 'invalid_status',
      'status', v_ord.status
    );
  end if;

  begin
    perform set_config('batata.allow_order_status_transition', '1', true);
  exception when others then null;
  end;
  -- C1-302: stamp shipped_at (BEFORE trigger) altera NEW.shipped_at -> money_cols
  -- exige allow_internal_order_cols. GUC e local a transaccao (nao vaza).
  begin
    perform set_config('batata.allow_internal_order_cols', '1', true);
  exception when others then null;
  end;

  update public.orders
  set status = 'enviado'
  where id = v_ord.id
  returning * into v_ord;

  return jsonb_build_object(
    'ok', true,
    'order_id', v_ord.id,
    'status', v_ord.status,
    'shipped_at', v_ord.shipped_at
  );
end;
$function$;
