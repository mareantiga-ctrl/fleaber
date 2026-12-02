CREATE OR REPLACE FUNCTION public.batata_bundle_validate_quote(p_bundle_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_b public.product_bundles%rowtype;
  v_fp text;
  v_dead int := 0;
  v_held int := 0;
  v_pid uuid;
  v_need int;
  v_check jsonb;
begin
  perform public.batata_bundle_touch_expiry(p_bundle_id);
  select * into v_b from public.product_bundles where id = p_bundle_id;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  if v_b.status = 'expired' then
    return jsonb_build_object('ok', false, 'error', 'expired', 'status', 'expired');
  end if;
  if v_b.status is distinct from 'awaiting_payment' then
    return jsonb_build_object('ok', false, 'error', 'not_awaiting_payment', 'status', v_b.status);
  end if;

  v_fp := public.batata_bundle_quote_fingerprint(v_b.product_ids);
  if v_fp is distinct from v_b.quote_fingerprint then
    return jsonb_build_object(
      'ok', false,
      'error', 'quote_stale_price_or_composition',
      'message', 'Preço ou composição mudou. É necessária nova confirmação da vendedora.'
    );
  end if;

  select count(*)::int into v_dead
  from unnest(v_b.product_ids) as pid
  join public.products p on p.id = pid
  where coalesce(p.is_sold, false) = true
     or coalesce(p.list_on_marketplace, false) = false;
  if v_dead > 0 then
    return jsonb_build_object(
      'ok', false,
      'error', 'article_unavailable',
      'message', 'Um ou mais artigos já não estão disponíveis.'
    );
  end if;

  for v_pid, v_need in
    select x.pid, count(*)::int
    from unnest(v_b.product_ids) as x(pid)
    group by x.pid
  loop
    -- Disponível = stock − holds de outros (pedido de conjunto NÃO holda)
    v_check := public.batata_product_checkout_available(v_pid, null, v_need, null);
    if coalesce((v_check->>'ok')::boolean, false) is not true then
      v_held := v_held + 1;
    end if;
  end loop;
  if v_held > 0 then
    return jsonb_build_object(
      'ok', false,
      'error', 'stock_insufficient',
      'message', 'Stock insuficiente (vendido ou em checkout por outra pessoa).'
    );
  end if;

  return jsonb_build_object(
    'ok', true,
    'bundle_id', p_bundle_id,
    'status', v_b.status,
    'articles_cents', v_b.articles_cents,
    'shipping_cents', v_b.shipping_cents,
    'protection_cents', v_b.protection_cents,
    'grand_total_cents', v_b.grand_total_cents,
    'quote_weight_band', v_b.quote_weight_band,
    'quote_shipping_modality', v_b.quote_shipping_modality
  );
end;
$function$
