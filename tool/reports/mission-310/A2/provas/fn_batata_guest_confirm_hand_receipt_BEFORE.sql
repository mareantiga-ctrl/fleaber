CREATE OR REPLACE FUNCTION public.batata_guest_confirm_hand_receipt(p_order_id uuid, p_guest_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_tok text := trim(coalesce(p_guest_token, ''));
  v_hash text;
  v_guest uuid;
  v_order public.orders%rowtype;
begin
  if p_order_id is null then
    return jsonb_build_object('ok', false, 'error', 'missing_order');
  end if;
  if length(v_tok) < 32 then
    return jsonb_build_object('ok', false, 'error', 'invalid_guest_token');
  end if;
  v_hash := encode(extensions.digest(v_tok, 'sha256'), 'hex');

  select g.id into v_guest
  from public.commerce_guest_sessions g
  where g.token_hash = v_hash
    and g.revoked_at is null
    and g.expires_at > timezone('utc', now())
  limit 1;
  if v_guest is null then
    return jsonb_build_object('ok', false, 'error', 'guest_not_found');
  end if;

  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  if v_order.guest_session_id is distinct from v_guest then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;
  if v_order.buyer_id is not null then
    return jsonb_build_object('ok', false, 'error', 'not_guest_order');
  end if;
  if not public.batata_shipping_method_is_hand(coalesce(v_order.shipping_method, '')) then
    return jsonb_build_object('ok', false, 'error', 'not_hand');
  end if;
  if lower(coalesce(v_order.status, '')) = 'concluido' then
    return jsonb_build_object('ok', true, 'already', true, 'order_id', v_order.id);
  end if;
  if lower(coalesce(v_order.status, '')) not in ('enviado', 'entregue') then
    return jsonb_build_object(
      'ok', false,
      'error', 'invalid_status',
      'status', v_order.status
    );
  end if;

  perform set_config('batata.allow_internal_order_cols', '1', true);
  perform set_config('batata.allow_order_status_transition', '1', true);

  update public.orders
  set status = 'concluido',
      delivered_at = coalesce(delivered_at, timezone('utc', now()))
  where id = v_order.id;

  return jsonb_build_object('ok', true, 'order_id', v_order.id, 'status', 'concluido');
end;
$function$
