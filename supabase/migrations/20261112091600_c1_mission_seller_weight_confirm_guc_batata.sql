-- C1 mission · weight confirm GUC (Stripe e2e HARNESS fail)

CREATE OR REPLACE FUNCTION public.batata_seller_confirm_shipping_weight(p_order_id uuid, p_actual_kg numeric DEFAULT NULL::numeric, p_actual_band text DEFAULT NULL::text, p_action text DEFAULT 'confirm'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_band text;
  v_charged text;
  v_modality text;
  v_price_from numeric;
  v_price_to numeric;
  v_delta_cents integer;
  v_charge integer;
  v_grossup integer;
  v_adj_id uuid;
  v_flag_w boolean;
  v_flag_d boolean;
  v_nid uuid;
  v_expires timestamptz;
  v_fee jsonb;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'auth_required');
  end if;
  v_flag_w := public.batata_flag_enabled('order_weight_confirm_enabled');
  v_flag_d := public.batata_flag_enabled('order_shipping_delta_enabled');
  if not v_flag_w then
    return jsonb_build_object('ok', false, 'error', 'weight_confirm_disabled');
  end if;

  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  if v_order.seller_id is distinct from v_uid and not coalesce(public.batata_is_admin(), false) then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;
  if lower(coalesce(v_order.status, '')) not in ('pago', 'premio_rifa') then
    return jsonb_build_object('ok', false, 'error', 'status_blocked');
  end if;

  -- Money-cols / deadline guard: seller weight confirm is an authorized server path.
  perform set_config('batata.allow_internal_order_cols', '1', true);

  -- ZIP149: conjuntos com regra nova — portes já cobrados na cotação; sem 2.º pagamento
  if v_order.bundle_id is not null
     and exists (
       select 1 from public.product_bundles b
       where b.id = v_order.bundle_id
         and coalesce(b.rule_version, '') = 'quote_before_pay_v1'
     ) then
    update public.orders set
      shipping_weight_actual_kg = p_actual_kg,
      shipping_weight_actual_band = coalesce(
        nullif(trim(coalesce(p_actual_band, '')), ''),
        public.batata_dpd_weight_band(p_actual_kg)
      ),
      weight_confirmed_at = now(),
      weight_confirm_status = 'confirmed_same',
      shipping_delta_status = 'none'
    where id = p_order_id;
    return jsonb_build_object(
      'ok', true,
      'result', 'bundle_prequoted_no_delta',
      'message', 'Conjunto: portes já incluídos na cotação pré-pagamento.'
    );
  end if;

  if coalesce(v_order.weight_confirm_status, '') in ('confirmed_same', 'assumed_by_seller', 'delta_paid') then
    return jsonb_build_object('ok', false, 'error', 'already_confirmed');
  end if;
  if exists (
    select 1 from public.order_shipping_adjustments a
    where a.order_id = p_order_id and a.status = 'pending'
  ) then
    return jsonb_build_object('ok', false, 'error', 'delta_already_pending');
  end if;

  v_band := nullif(trim(coalesce(p_actual_band, '')), '');
  if v_band is null and p_actual_kg is not null and p_actual_kg > 0 then
    v_band := public.batata_dpd_weight_band(p_actual_kg);
  end if;
  if v_band is null or v_band = 'over_10' then
    return jsonb_build_object('ok', false, 'error', 'weight_invalid',
      'message', 'Indica peso ou escalão válido (máx. 10 kg).');
  end if;

  v_charged := coalesce(v_order.shipping_weight_charged_band, v_order.shipping_weight_band);
  if v_charged is null then
    return jsonb_build_object('ok', false, 'error', 'no_charged_band');
  end if;
  v_modality := coalesce(v_order.shipping_modality,
    case when coalesce(v_order.delivery_point_ref, '') <> '' then 'shop_to_shop' else 'shop_to_home' end);

  update public.orders set
    shipping_weight_actual_kg = p_actual_kg,
    shipping_weight_actual_band = v_band,
    weight_confirmed_at = now()
  where id = p_order_id;

  if v_band = v_charged or (p_action = 'confirm' and v_band = v_charged) then
    update public.orders set
      weight_confirm_status = 'confirmed_same',
      shipping_delta_status = 'none'
    where id = p_order_id;
    perform public.batata_ship_clock_resume(p_order_id);
    return jsonb_build_object('ok', true, 'result', 'confirmed_same', 'band', v_band);
  end if;

  if p_action = 'assume' then
    update public.orders set
      weight_confirm_status = 'assumed_by_seller',
      shipping_delta_status = 'assumed'
    where id = p_order_id;
    insert into public.order_shipping_adjustments (
      order_id, status, band_from, band_to, modality,
      shipping_delta_cents, stripe_fee_grossup_cents, amount_charge_cents,
      buyer_id, seller_id, expires_at, assumed_at
    ) values (
      p_order_id, 'assumed', v_charged, v_band, v_modality,
      0, 0, 0,
      v_order.buyer_id, v_order.seller_id, now() + interval '48 hours', now()
    );
    perform public.batata_ship_clock_resume(p_order_id);
    return jsonb_build_object('ok', true, 'result', 'assumed', 'band', v_band);
  end if;

  if not v_flag_d then
    return jsonb_build_object('ok', false, 'error', 'shipping_delta_disabled');
  end if;

  select price_eur into v_price_from
  from public.dpd_shipping_rates
  where modality = v_modality and weight_band = v_charged and active
  limit 1;
  select price_eur into v_price_to
  from public.dpd_shipping_rates
  where modality = v_modality and weight_band = v_band and active
  limit 1;
  if v_price_from is null or v_price_to is null then
    return jsonb_build_object('ok', false, 'error', 'rate_missing');
  end if;
  v_delta_cents := greatest(round((v_price_to - v_price_from) * 100)::int, 0);
  if v_delta_cents <= 0 then
    update public.orders set
      weight_confirm_status = 'confirmed_same',
      shipping_delta_status = 'none'
    where id = p_order_id;
    return jsonb_build_object('ok', true, 'result', 'confirmed_same', 'band', v_band);
  end if;

  v_fee := public.batata_shipping_delta_charge_cents(v_delta_cents);
  v_grossup := coalesce((v_fee->>'stripe_fee_grossup_cents')::int, 0);
  v_charge := coalesce((v_fee->>'amount_charge_cents')::int, v_delta_cents);
  v_expires := timezone('utc', now()) + interval '48 hours';

  insert into public.order_shipping_adjustments (
    order_id, status, band_from, band_to, modality,
    shipping_delta_cents, stripe_fee_grossup_cents, amount_charge_cents,
    buyer_id, seller_id, expires_at
  ) values (
    p_order_id, 'pending', v_charged, v_band, v_modality,
    v_delta_cents, v_grossup, v_charge,
    v_order.buyer_id, v_order.seller_id, v_expires
  ) returning id into v_adj_id;

  update public.orders set
    weight_confirm_status = 'delta_requested',
    shipping_delta_status = 'pending'
  where id = p_order_id;
  perform public.batata_ship_clock_pause(p_order_id);

  begin
    v_nid := public.batata_emit_user_notification(
      p_recipient_id := v_order.buyer_id,
      p_kind := 'shipping_delta_requested',
      p_title := 'Diferença de portes a pagar',
      p_body := format(
        'O vendedor pediu %s € de diferença de portes (escalão %s→%s). Tens 48 horas.',
        to_char(v_charge / 100.0, 'FM999990.00'),
        v_charged,
        v_band
      ),
      p_chat_id := null,
      p_product_id := v_order.product_id,
      p_offer_id := null,
      p_actor_id := v_uid,
      p_dedupe_key := 'ship_delta:' || p_order_id::text || ':requested',
      p_order_id := p_order_id
    );
  exception when others then
    v_nid := null;
  end;

  return jsonb_build_object(
    'ok', true,
    'result', 'delta_requested',
    'adjustment_id', v_adj_id,
    'shipping_delta_cents', v_delta_cents,
    'stripe_fee_grossup_cents', v_grossup,
    'amount_charge_cents', v_charge,
    'expires_at', v_expires,
    'band_from', v_charged,
    'band_to', v_band,
    'notification_id', v_nid,
    'c2_email_kind', 'shipping_delta_requested'
  );
end;
$function$

