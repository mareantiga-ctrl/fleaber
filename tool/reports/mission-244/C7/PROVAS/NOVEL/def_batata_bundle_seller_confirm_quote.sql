CREATE OR REPLACE FUNCTION public.batata_bundle_seller_confirm_quote(p_bundle_id uuid, p_weight_kg numeric, p_weight_band text DEFAULT NULL::text, p_shipping_modality text DEFAULT 'shop_to_shop'::text, p_shipping_method text DEFAULT 'Envio Transportadora (DPD)'::text, p_delivery_point_ref text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_b public.product_bundles%rowtype;
  v_band text;
  v_modality text;
  v_ship_method text;
  v_articles_cents int;
  v_ship_cents int;
  v_prot_cents int;
  v_total int;
  v_fp text;
  v_lines jsonb := '[]'::jsonb;
  v_delivery jsonb;
  v_pid uuid;
  v_qty int;
  v_sub numeric;
  v_pct numeric(12, 2);
  v_disc numeric(12, 2);
  v_expected numeric(12, 2);
  v_dead int;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'auth_required');
  end if;
  if not public.batata_flag_enabled('bundle_quote_before_pay_v1') then
    return jsonb_build_object('ok', false, 'error', 'flag_disabled');
  end if;

  perform public.batata_bundle_touch_expiry(p_bundle_id);
  select * into v_b from public.product_bundles where id = p_bundle_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  if v_b.seller_id is distinct from v_uid and not coalesce(public.batata_is_admin(), false) then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;
  if v_b.status = 'expired' then
    return jsonb_build_object('ok', false, 'error', 'expired');
  end if;
  if v_b.status is distinct from 'pending' then
    return jsonb_build_object('ok', false, 'error', 'status_blocked', 'status', v_b.status);
  end if;

  select count(*)::int into v_dead
  from unnest(v_b.product_ids) pid
  join public.products p on p.id = pid
  where coalesce(p.is_sold, false) or not coalesce(p.list_on_marketplace, false);
  if v_dead > 0 then
    return jsonb_build_object('ok', false, 'error', 'article_unavailable');
  end if;

  v_band := nullif(trim(coalesce(p_weight_band, '')), '');
  if v_band is null and p_weight_kg is not null and p_weight_kg > 0 then
    v_band := public.batata_dpd_weight_band(p_weight_kg);
  end if;
  if v_band is null or v_band = 'over_10' then
    return jsonb_build_object('ok', false, 'error', 'weight_invalid');
  end if;

  v_modality := lower(trim(coalesce(p_shipping_modality, 'shop_to_shop')));
  if v_modality not in ('shop_to_shop', 'shop_to_home') then
    v_modality := 'shop_to_shop';
  end if;
  v_ship_method := coalesce(nullif(trim(p_shipping_method), ''), 'Envio Transportadora (DPD)');

  for v_pid, v_qty in
    select x.pid, count(*)::int from unnest(v_b.product_ids) x(pid) group by x.pid
  loop
    v_lines := v_lines || jsonb_build_array(jsonb_build_object(
      'product_id', v_pid, 'quantity', v_qty
    ));
  end loop;

  v_sub := public.batata_product_bundles_catalog_subtotal(v_b.product_ids);
  if coalesce(v_sub, 0) <= 0 then
    return jsonb_build_object('ok', false, 'error', 'article_unavailable');
  end if;
  v_pct := least(greatest(coalesce(v_b.discount_pct, 0), 0), 50);
  v_disc := round(v_sub * (v_pct / 100.0), 2);
  v_expected := greatest(v_sub - v_disc, 0);
  -- Fail-closed underpay: never seal articles from hostile total_eur below catalog.
  if coalesce(v_b.total_eur, 0) + 0.009 < v_expected then
    return jsonb_build_object(
      'ok', false,
      'error', 'bundle_total_below_catalog',
      'catalog_eur', v_expected,
      'row_total_eur', v_b.total_eur
    );
  end if;
  v_articles_cents := round(v_expected * 100)::int;

  v_delivery := jsonb_build_object(
    'shipping_modality', v_modality,
    'shipping_weight_band', v_band,
    'shipping_weight_kg', p_weight_kg,
    'use_delivery_weight', true,
    'seller_confirmed_weight', true,
    'delivery_point_ref', nullif(trim(coalesce(p_delivery_point_ref, '')), '')
  );
  v_ship_cents := public.batata_commerce_quote_shipping_cents(
    v_ship_method, v_lines, v_delivery
  );
  v_prot_cents := public.batata_commerce_protection_fee_cents(v_articles_cents, v_ship_cents);
  v_total := v_articles_cents + v_ship_cents + v_prot_cents;
  v_fp := public.batata_bundle_quote_fingerprint(v_b.product_ids);

  update public.product_bundles set
    status = 'awaiting_payment',
    responded_at = timezone('utc', now()),
    quoted_at = timezone('utc', now()),
    quote_shipping_method = v_ship_method,
    quote_shipping_modality = v_modality,
    quote_weight_kg = p_weight_kg,
    quote_weight_band = v_band,
    quote_delivery_point_ref = nullif(trim(coalesce(p_delivery_point_ref, '')), ''),
    subtotal_eur = v_sub,
    discount_pct = v_pct,
    discount_eur = v_disc,
    total_eur = v_expected,
    articles_cents = v_articles_cents,
    shipping_cents = v_ship_cents,
    protection_cents = v_prot_cents,
    grand_total_cents = v_total,
    quote_fingerprint = v_fp,
    quote_invalidated_at = null,
    quote_invalidation_reason = null,
    rule_version = 'quote_before_pay_v1',
    pay_expires_at = case
      when public.batata_flag_enabled('bundle_awaiting_payment_deadline_enabled')
        then timezone('utc', now()) + interval '24 hours'
      else null
    end
  where id = p_bundle_id;

  begin
    perform public.batata_emit_user_notification_trusted(
      v_b.buyer_id,
      'bundle_quote_ready',
      'Preço final do conjunto',
      format(
        'Artigos %s € + portes %s € + Proteção %s € = %s €. Podes pagar ou desistir.',
        to_char(v_articles_cents / 100.0, 'FM999990.00'),
        to_char(v_ship_cents / 100.0, 'FM999990.00'),
        to_char(v_prot_cents / 100.0, 'FM999990.00'),
        to_char(v_total / 100.0, 'FM999990.00')
      ),
      v_b.chat_id, null, null, v_uid,
      'bundle_quote_ready:' || p_bundle_id::text
    );
  exception when others then
    null;
  end;

  return jsonb_build_object(
    'ok', true,
    'bundle_id', p_bundle_id,
    'status', 'awaiting_payment',
    'articles_cents', v_articles_cents,
    'shipping_cents', v_ship_cents,
    'protection_cents', v_prot_cents,
    'grand_total_cents', v_total,
    'quote_weight_band', v_band,
    'quote_shipping_modality', v_modality,
    'pay_expires_at', (
      select pay_expires_at from public.product_bundles where id = p_bundle_id
    ),
    'stock_held', false,
    'c2_email_kind', 'bundle_quote_ready'
  );
end;
$function$
