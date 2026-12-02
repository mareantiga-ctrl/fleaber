-- ZIP 208 Fase A — C8-F-001 / F-002 / F-003 (+ C8-F-006 mao exact no quote)
-- Preserva ZIP 207 (attempt imutável, begin férias, held_qty).

-- ---------------------------------------------------------------------------
-- C8-F-001: shipping_cents_override só com GUC interno / service_role
-- C8-F-006 / C7-F-005: mão por allowlist exacta (sem like %mao%)
-- ---------------------------------------------------------------------------
create or replace function public.batata_commerce_quote_shipping_cents(
  p_shipping_method text,
  p_lines jsonb default null,
  p_delivery jsonb default null
)
returns integer
language plpgsql
stable
security definer
set search_path = public
as $function$
declare
  m text := lower(trim(coalesce(p_shipping_method, '')));
  v_hand boolean := false;
  v_carrier boolean := false;
  v_modality text;
  v_kg numeric;
  v_band text;
  v_quote jsonb;
  v_cents int;
  v_ref text;
  v_use_delivery_weight boolean := false;
  v_allow_override boolean := false;
begin
  if m = '' then
    raise exception 'invalid_shipping_method' using errcode = '22023';
  end if;

  v_allow_override :=
    coalesce(auth.role(), '') = 'service_role'
    or coalesce(current_setting('batata.allow_shipping_override', true), '') = '1'
    or coalesce(current_setting('batata.commerce_engine', true), '') = '1';

  if p_delivery is not null
     and nullif(trim(coalesce(p_delivery->>'shipping_cents_override', '')), '') is not null then
    if not v_allow_override then
      raise exception 'shipping_override_forbidden' using errcode = '42501';
    end if;
    v_cents := (p_delivery->>'shipping_cents_override')::int;
    if v_cents is null or v_cents < 0 then
      raise exception 'invalid_shipping_amount' using errcode = '22023';
    end if;
    return v_cents;
  end if;

  -- Exact allowlist only (C8-F-006)
  v_hand := m in (
    'hand', 'mao', 'mão', 'pickup', 'entrega_mao', 'entrega_mão',
    'entrega em mao', 'entrega em mão', 'levantamento',
    'entrega em mão (€0.00)', 'entrega em mao (€0.00)'
  );

  if m like '%transportadora%' or m like '%dpd%' or m like '%carrier%'
     or m like '%3.50%' or m like '%3,50%' then
    v_hand := false;
    v_carrier := true;
  end if;

  if v_hand and not v_carrier then
    v_ref := nullif(trim(coalesce(p_delivery->>'delivery_point_ref', '')), '');
    if m = 'pickup' and v_ref is not null then
      v_carrier := true;
    else
      return 0;
    end if;
  end if;

  if not v_carrier and not (
    m in ('carrier', 'transportadora', 'ctt', 'correios', 'dpd', 'envio dpd')
    or m like '%transportadora%' or m like '%carrier%' or m like '%dpd%'
  ) then
    return public.batata_commerce_shipping_cents(p_shipping_method);
  end if;

  v_ref := nullif(trim(coalesce(p_delivery->>'delivery_point_ref', '')), '');
  v_modality := lower(trim(coalesce(
    nullif(p_delivery->>'shipping_modality', ''),
    nullif(p_delivery->>'dpd_service', ''),
    case when v_ref is not null then 'shop_to_shop' else 'shop_to_shop' end
  )));
  if v_modality not in ('shop_to_shop', 'shop_to_home') then
    v_modality := 'shop_to_shop';
  end if;

  v_use_delivery_weight := coalesce((p_delivery->>'use_delivery_weight')::boolean, false)
    or coalesce((p_delivery->>'seller_confirmed_weight')::boolean, false);

  v_band := nullif(trim(coalesce(p_delivery->>'shipping_weight_band', '')), '');
  if v_use_delivery_weight then
    v_kg := nullif(trim(coalesce(p_delivery->>'shipping_weight_kg', '')), '')::numeric;
  else
    select max(p.shipping_weight_kg)
      into v_kg
    from jsonb_array_elements(coalesce(p_lines, '[]'::jsonb)) e
    join public.products p
      on p.id = nullif(trim(coalesce(e->>'product_id', '')), '')::uuid
    where p.shipping_weight_kg is not null;
    if v_kg is null then
      v_kg := nullif(trim(coalesce(p_delivery->>'shipping_weight_kg', '')), '')::numeric;
    end if;
  end if;

  v_quote := public.batata_dpd_quote_shipping(v_modality, v_kg, v_band, false);
  if coalesce((v_quote->>'ok')::boolean, false) is not true then
    if coalesce(v_quote->>'error', '') = 'weight_required' then
      v_quote := public.batata_dpd_quote_shipping(v_modality, 2.0, '0_3', false);
    end if;
  end if;

  if coalesce((v_quote->>'ok')::boolean, false) is not true then
    raise exception '%', coalesce(v_quote->>'message', v_quote->>'error', 'invalid_shipping')
      using errcode = '22023';
  end if;

  v_cents := round((coalesce(v_quote->>'price_eur', '0'))::numeric * 100)::int;
  if v_cents < 0 then
    raise exception 'invalid_shipping_amount' using errcode = '22023';
  end if;
  return v_cents;
end;
$function$;

create or replace function public.batata_commerce_shipping_cents(p_method text)
returns integer
language plpgsql
immutable
as $function$
declare
  m text := lower(trim(coalesce(p_method, '')));
begin
  if m = '' then
    raise exception 'invalid_shipping_method' using errcode = '22023';
  end if;
  if m in (
    'hand', 'mao', 'mão', 'pickup', 'entrega_mao', 'entrega_mão',
    'entrega em mao', 'entrega em mão', 'levantamento',
    'entrega em mão (€0.00)', 'entrega em mao (€0.00)'
  ) then
    return 0;
  end if;
  if m in (
    'carrier', 'transportadora', 'ctt', 'correios', 'dpd', 'envio dpd',
    'envio transportadora (€3.50)', 'envio transportadora (€3,50)'
  ) or m like '%transportadora%' or m like '%carrier%' or m like '%dpd%' then
    return 350;
  end if;
  raise exception 'invalid_shipping_method' using errcode = '22023';
end;
$function$;

-- Bundle begin: patch GUC em apply_fase_a_208.py (preserva corpo PROD)

-- ---------------------------------------------------------------------------
-- C8-F-003 / C7-F-025: mark purchased só service_role (+ prova de pagamento)
-- ---------------------------------------------------------------------------
create or replace function public.batata_bundle_mark_purchased(p_bundle_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_b public.product_bundles%rowtype;
  v_role text := coalesce(auth.role(), '');
  v_paid boolean := false;
begin
  if v_role is distinct from 'service_role'
     and coalesce(current_setting('batata.commerce_confirm', true), '') is distinct from '1'
     and coalesce(current_setting('batata.commerce_engine', true), '') is distinct from '1' then
    raise exception 'bundle_mark_purchased_forbidden' using errcode = '42501';
  end if;

  select * into v_b from public.product_bundles where id = p_bundle_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;

  if v_b.status = 'purchased' then
    return jsonb_build_object('ok', true, 'status', v_b.status, 'already', true);
  end if;

  -- Exigir pelo menos uma order do bundle paga / com captura Stripe
  select exists (
    select 1 from public.orders o
    where o.bundle_id = p_bundle_id
      and (
        lower(trim(coalesce(o.status, ''))) in (
          'pago', 'enviado', 'entregue', 'concluido'
        )
        or coalesce(o.amount_paid_cents, 0) > 0
        or coalesce(o.stripe_payment_intent_id, '') <> ''
        or coalesce(o.stripe_checkout_session_id, '') <> ''
      )
  ) into v_paid;

  if not v_paid
     and coalesce(current_setting('batata.commerce_confirm', true), '') is distinct from '1' then
    return jsonb_build_object('ok', false, 'error', 'payment_required');
  end if;

  if v_b.status not in ('awaiting_payment', 'pending', 'accepted') then
    return jsonb_build_object('ok', true, 'status', v_b.status, 'already', true);
  end if;

  update public.product_bundles
  set status = 'purchased',
      responded_at = coalesce(responded_at, timezone('utc', now()))
  where id = p_bundle_id
    and status in ('awaiting_payment', 'pending', 'accepted');

  return jsonb_build_object('ok', true, 'bundle_id', p_bundle_id, 'status', 'purchased');
end;
$$;

revoke all on function public.batata_bundle_mark_purchased(uuid) from public;
revoke all on function public.batata_bundle_mark_purchased(uuid) from anon, authenticated;
grant execute on function public.batata_bundle_mark_purchased(uuid) to service_role;

-- ---------------------------------------------------------------------------
-- C8-F-002 (+ C7-F-021 ship inputs): buyer não escreve free/weight/cents ship
-- ---------------------------------------------------------------------------
create or replace function public.batata_orders_guard_money_cols()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_old_st text;
  v_paid boolean;
  v_internal boolean := false;
  v_allow_ttl boolean := false;
  v_bundle_buyer uuid;
  v_bundle_st text;
begin
  v_internal :=
    coalesce(current_setting('batata.allow_internal_order_cols', true), '') = '1'
    or coalesce(current_setting('batata.wallet_internal', true), '') = '1'
    or coalesce(current_setting('batata.commerce_confirm', true), '') = '1'
    or coalesce(current_setting('batata.commerce_engine', true), '') = '1';

  if v_uid is null or v_role is distinct from 'authenticated' then
    return NEW;
  end if;

  if TG_OP = 'INSERT' then
    if lower(trim(coalesce(NEW.status, ''))) in (
      'pago', 'enviado', 'entregue', 'concluido', 'devolvida'
    ) then
      NEW.status := 'reserva_pendente';
    end if;
    NEW.stripe_checkout_session_id := null;
    NEW.stripe_payment_intent_id := null;
    NEW.stripe_refund_id := null;
    NEW.amount_paid_cents := null;
    NEW.wallet_release_processed_at := null;
    NEW.auto_feedback_processed_at := null;
    if not v_internal then
      NEW.checkout_attempt_id := null;
      NEW.shipping_free_by_seller := false;
      NEW.shipping_cents_charged := null;
      NEW.dpd_accept_at := null;
      NEW.dpd_tracking_code := null;
      NEW.ship_clock_paused_at := null;
      NEW.shipped_at := null;
    end if;
    if NEW.reservation_expires_at is not null then
      NEW.reservation_expires_at := now() + interval '5 days';
    end if;
  end if;

  if NEW.bundle_id is not null
     and (TG_OP = 'INSERT' or NEW.bundle_id is distinct from OLD.bundle_id) then
    select lower(trim(coalesce(b.status, ''))), b.buyer_id
      into v_bundle_st, v_bundle_buyer
    from public.product_bundles b
    where b.id = NEW.bundle_id;
    if not found then
      raise exception 'order_bundle_not_found' using errcode = '23514';
    end if;
    if v_bundle_buyer is distinct from NEW.buyer_id then
      raise exception 'order_bundle_buyer_mismatch' using errcode = '42501';
    end if;
    if v_bundle_st = 'accepted' and coalesce(NEW.quantity, 1) > 1 then
      raise exception 'bundle_order_quantity_must_be_one' using errcode = '23514';
    end if;
  end if;

  if TG_OP = 'INSERT' then
    return NEW;
  end if;

  if NEW.checkout_attempt_id is distinct from OLD.checkout_attempt_id then
    if not v_internal then
      raise exception 'order_checkout_attempt_immutable' using errcode = '42501';
    end if;
  end if;

  if NEW.buyer_id is distinct from OLD.buyer_id
     or NEW.seller_id is distinct from OLD.seller_id
     or NEW.product_id is distinct from OLD.product_id
     or NEW.stripe_checkout_session_id is distinct from OLD.stripe_checkout_session_id
     or NEW.stripe_payment_intent_id is distinct from OLD.stripe_payment_intent_id
     or NEW.stripe_refund_id is distinct from OLD.stripe_refund_id
     or NEW.amount_paid_cents is distinct from OLD.amount_paid_cents
     or NEW.price_total is distinct from OLD.price_total
     or NEW.contract_unit_cents is distinct from OLD.contract_unit_cents
     or NEW.contract_qty is distinct from OLD.contract_qty
     or NEW.quantity is distinct from OLD.quantity
     or NEW.payment_method is distinct from OLD.payment_method
  then
    raise exception 'order_money_fields_immutable' using errcode = '42501';
  end if;

  v_old_st := lower(trim(coalesce(OLD.status, '')));
  v_paid := v_old_st in (
    'pago', 'enviado', 'entregue', 'concluido', 'premio_rifa',
    'pedido_devolucao', 'em_devolucao', 'devolucao_entregue',
    'disputa_devolucao_vendedor', 'devolvida'
  ) or coalesce(OLD.amount_paid_cents, 0) > 0
    or coalesce(OLD.stripe_payment_intent_id, '') <> '';

  -- C8-F-002: free shipping só vendedor (pré-pago) ou engine
  if NEW.shipping_free_by_seller is distinct from OLD.shipping_free_by_seller then
    if not v_internal then
      if v_uid is distinct from NEW.seller_id then
        raise exception 'order_shipping_free_seller_only' using errcode = '42501';
      end if;
      if v_paid then
        raise exception 'order_shipping_free_frozen' using errcode = '42501';
      end if;
    end if;
  end if;

  -- C7-F-021 / C8-F-005: campos de portes/DPD não escritos pelo buyer
  if not v_internal then
    if v_uid = NEW.buyer_id and v_uid is distinct from NEW.seller_id then
      if NEW.shipping_cents_charged is distinct from OLD.shipping_cents_charged
         or NEW.shipping_weight_kg is distinct from OLD.shipping_weight_kg
         or NEW.shipping_weight_band is distinct from OLD.shipping_weight_band
         or NEW.shipping_weight_charged_kg is distinct from OLD.shipping_weight_charged_kg
         or NEW.shipping_weight_charged_band is distinct from OLD.shipping_weight_charged_band
         or NEW.shipping_modality is distinct from OLD.shipping_modality
         or NEW.dpd_service is distinct from OLD.dpd_service
         or NEW.dpd_tracking_code is distinct from OLD.dpd_tracking_code
         or NEW.dpd_accept_at is distinct from OLD.dpd_accept_at
         or NEW.ship_clock_paused_at is distinct from OLD.ship_clock_paused_at
         or NEW.shipped_at is distinct from OLD.shipped_at
      then
        raise exception 'order_shipping_fields_immutable_buyer' using errcode = '42501';
      end if;
    end if;
    -- vendedor também não forja accept/tracking/shipped sem engine
    if NEW.dpd_accept_at is distinct from OLD.dpd_accept_at
       or NEW.dpd_tracking_code is distinct from OLD.dpd_tracking_code
       or NEW.shipped_at is distinct from OLD.shipped_at
       or NEW.ship_clock_paused_at is distinct from OLD.ship_clock_paused_at
       or NEW.shipping_cents_charged is distinct from OLD.shipping_cents_charged
    then
      if v_uid = NEW.seller_id then
        raise exception 'order_carrier_fields_server_only' using errcode = '42501';
      end if;
    end if;
  end if;

  if not v_internal then
    if NEW.wallet_release_processed_at is distinct from OLD.wallet_release_processed_at then
      raise exception 'order_wallet_release_flag_immutable' using errcode = '42501';
    end if;
    if NEW.auto_feedback_processed_at is distinct from OLD.auto_feedback_processed_at then
      raise exception 'order_auto_feedback_flag_immutable' using errcode = '42501';
    end if;
    if NEW.wallet_refund_processed_at is distinct from OLD.wallet_refund_processed_at then
      NEW.wallet_refund_processed_at := OLD.wallet_refund_processed_at;
    end if;
    if NEW.stock_units_applied is distinct from OLD.stock_units_applied then
      NEW.stock_units_applied := OLD.stock_units_applied;
    end if;
  end if;

  if NEW.returned_at is distinct from OLD.returned_at then
    NEW.returned_at := OLD.returned_at;
  end if;

  if NEW.reservation_expires_at is distinct from OLD.reservation_expires_at then
    if NEW.reservation_expires_at is not null
       and NEW.reservation_expires_at > now() + interval '5 days' + interval '1 hour' then
      NEW.reservation_expires_at := now() + interval '5 days';
    end if;

    if OLD.reservation_expires_at is not null
       and OLD.reservation_expires_at < now() then
      NEW.reservation_expires_at := OLD.reservation_expires_at;
    elsif OLD.reservation_expires_at is not null then
      v_allow_ttl :=
        (
          lower(trim(coalesce(OLD.status, ''))) = 'reserva_pendente'
          and lower(trim(coalesce(NEW.status, ''))) = 'reservado'
        )
        or (NEW.product_offer_id is distinct from OLD.product_offer_id);
      if not v_allow_ttl then
        NEW.reservation_expires_at := OLD.reservation_expires_at;
      end if;
    end if;
  end if;

  if v_paid and NEW.bundle_id is distinct from OLD.bundle_id then
    raise exception 'order_bundle_id_frozen_after_payment' using errcode = '42501';
  end if;

  return NEW;
end;
$function$;

comment on function public.batata_orders_guard_money_cols() is
  'ZIP208A: +ship free/weight/DPD fields; ZIP207 attempt imutável';

-- C8-F-004: patch cirúrgico em batata_orders_guard_paid_status via
-- tool/reports/208-fecho/apply_fase_a_208.py
-- (OLD.dpd_accept_at only — não aceitar NEW no mesmo UPDATE)

notify pgrst, 'reload schema';
