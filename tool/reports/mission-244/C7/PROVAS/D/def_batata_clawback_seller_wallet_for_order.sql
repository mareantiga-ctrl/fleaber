CREATE OR REPLACE FUNCTION public.batata_clawback_seller_wallet_for_order(p_order_id uuid)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_order public.orders%rowtype;
  v_credited numeric := 0;
  v_estornado numeric := 0;
  v_to_claw numeric := 0;
begin
  select * into v_order from public.orders where id = p_order_id for update;
  if not found or v_order.seller_id is null then
    return 0;
  end if;

  -- Lock económico da order (concorrência release||refund).
  perform pg_advisory_xact_lock(
    ('x' || substr(md5(p_order_id::text), 1, 16))::bit(64)::bigint
  );

  select coalesce(sum(amount), 0) into v_credited
  from public.wallet_transactions
  where order_id = p_order_id
    and wallet_id = v_order.seller_id
    and type = 'venda';

  select coalesce(sum(amount), 0) into v_estornado
  from public.wallet_transactions
  where order_id = p_order_id
    and wallet_id = v_order.seller_id
    and type = 'estorno';

  v_to_claw := greatest(v_credited - v_estornado, 0);
  if v_to_claw <= 0 then
    return 0;
  end if;

  -- Description inclui montante para ondas sucessivas (clawback → residual → clawback).
  if public.batata_debit_wallet_once(
    v_order.seller_id,
    v_order.id,
    v_to_claw,
    'Estorno venda encomenda #' || left(v_order.id::text, 8)
      || ' (' || to_char(v_to_claw, 'FM999990.00') || '€)'
  ) then
    raise log
      'BATATA_WALLET clawback_append order=% seller=% amount=%',
      p_order_id, v_order.seller_id, v_to_claw;
    return v_to_claw;
  end if;
  return 0;
end;
$function$
