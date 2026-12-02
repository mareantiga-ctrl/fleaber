CREATE OR REPLACE FUNCTION public.batata_product_checkout_available(p_product_id uuid, p_exclude_order_id uuid, p_need_qty integer, p_exclude_order_ids uuid[] DEFAULT NULL::uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_stock int;
  v_held int;
  v_avail int;
  v_need int := greatest(coalesce(p_need_qty, 1), 1);
  v_excl uuid[] := coalesce(p_exclude_order_ids, array[]::uuid[]);
  v_sold boolean;
begin
  if p_product_id is null then
    return jsonb_build_object('ok', false, 'error', 'missing_product');
  end if;

  perform pg_advisory_xact_lock(hashtext(p_product_id::text || ':checkout_stock'));

  select p.quantity, coalesce(p.is_sold, false)
  into v_stock, v_sold
  from public.products p
  where p.id = p_product_id
  for update;

  if v_stock is null then
    return jsonb_build_object('ok', false, 'error', 'product_not_found');
  end if;

  if v_sold then
    return jsonb_build_object(
      'ok', false,
      'error', 'product_sold',
      'stock', v_stock,
      'held', 0,
      'available', 0,
      'need', v_need
    );
  end if;

  if p_exclude_order_id is not null
     and not (p_exclude_order_id = any (v_excl)) then
    v_excl := array_append(v_excl, p_exclude_order_id);
  end if;

  v_held := public.batata_product_held_qty(p_product_id, null, v_excl);
  v_avail := greatest(v_stock - v_held, 0);

  return jsonb_build_object(
    'ok', v_avail >= v_need,
    'stock', v_stock,
    'held', v_held,
    'available', v_avail,
    'need', v_need
  );
end;
$function$
