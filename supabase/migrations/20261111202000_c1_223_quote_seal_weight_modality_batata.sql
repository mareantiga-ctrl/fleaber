-- SUPERSEDED BY ZIP224 — NÃO aplicar; ver tool/reports/224-fecho/APPLY_ORDER.md
-- ZIP223 — quote + seal: modality S2H≠S2S; peso por linha×qty; sem 2 kg.
-- PREPARADO; NÃO aplicar em PROD sem autorização.
-- Supersede 20261111191000 + corrige batata_commerce_seal_attempt_orders_shipping.

-- Helper: agrega peso de linhas JSON [{product_id, quantity}].
-- Qualquer artigo sem kg e sem band → weight_required (não ignora).
create or replace function public.batata_commerce_aggregate_lines_weight(p_lines jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $function$
declare
  e jsonb;
  v_pid uuid;
  v_qty int;
  v_kg numeric;
  v_band text;
  v_line_kg numeric;
  v_sum numeric := 0;
  v_any boolean := false;
  v_missing int := 0;
  v_band_max text := null;
begin
  for e in select * from jsonb_array_elements(coalesce(p_lines, '[]'::jsonb))
  loop
    v_pid := nullif(trim(coalesce(e->>'product_id', '')), '')::uuid;
    if v_pid is null then
      continue;
    end if;
    v_qty := greatest(1, coalesce(nullif(trim(coalesce(e->>'quantity', '')), '')::int, 1));
    v_any := true;

    select p.shipping_weight_kg, p.shipping_weight_band
      into v_kg, v_band
    from public.products p
    where p.id = v_pid;

    if not found then
      v_missing := v_missing + 1;
      continue;
    end if;

    if v_kg is not null and v_kg > 0 then
      v_line_kg := v_kg * v_qty;
      v_sum := v_sum + v_line_kg;
      v_band_max := public.batata_dpd_weight_band(v_sum);
    elsif v_band is not null and v_band in ('0_3', '3_6', '6_10') then
      v_line_kg := case v_band
        when '0_3' then 3::numeric
        when '3_6' then 6::numeric
        when '6_10' then 10::numeric
      end * v_qty;
      v_sum := v_sum + v_line_kg;
      v_band_max := case
        when v_band_max is null then v_band
        when v_band_max = '6_10' or v_band = '6_10' then '6_10'
        when v_band_max = '3_6' or v_band = '3_6' then '3_6'
        else '0_3'
      end;
    else
      v_missing := v_missing + 1;
    end if;
  end loop;

  if not v_any then
    return jsonb_build_object('ok', false, 'error', 'weight_required', 'message', 'Sem linhas de produto');
  end if;
  if v_missing > 0 then
    return jsonb_build_object(
      'ok', false,
      'error', 'weight_required',
      'message', format('%s artigo(s) sem peso/escalão', v_missing),
      'missing_lines', v_missing
    );
  end if;

  return jsonb_build_object(
    'ok', true,
    'total_kg', v_sum,
    'band', coalesce(v_band_max, public.batata_dpd_weight_band(v_sum))
  );
end;
$function$;

revoke all on function public.batata_commerce_aggregate_lines_weight(jsonb)
  from public, anon;
grant execute on function public.batata_commerce_aggregate_lines_weight(jsonb)
  to authenticated, service_role;

create or replace function public.batata_commerce_quote_shipping_cents(
  p_shipping_method text,
  p_lines jsonb default null,
  p_delivery jsonb default null
)
returns integer
language plpgsql
stable
security definer
set search_path to 'public'
as $function$
declare
  m text := lower(trim(coalesce(p_shipping_method, '')));
  v_modality text;
  v_kg numeric;
  v_band text;
  v_quote jsonb;
  v_cents int;
  v_ref text;
  v_agg jsonb;
  v_role text := coalesce(auth.role(), '');
  v_trust_delivery_weight boolean := false;
  v_provider text;
begin
  if m = '' then
    raise exception 'invalid_shipping_method' using errcode = '22023';
  end if;

  if m like '%mão%' or m like '%mao%' or m like '%hand%' then
    return 0;
  end if;

  if m not like '%dpd%'
     and m not like '%transportadora%'
     and m not like '%carrier%'
     and m not like '%envio%'
  then
    return public.batata_commerce_shipping_cents(p_shipping_method);
  end if;

  v_ref := nullif(trim(coalesce(
    p_delivery->>'delivery_point_ref',
    p_delivery->>'point_ref',
    ''
  )), '');
  v_provider := lower(trim(coalesce(p_delivery->>'delivery_point_provider', '')));

  -- ZIP223 / D3-F-004: sem PUDO → shop_to_home (nunca default duplo S2S).
  v_modality := lower(trim(coalesce(
    nullif(p_delivery->>'shipping_modality', ''),
    nullif(p_delivery->>'dpd_service', ''),
    case
      when v_ref is not null then 'shop_to_shop'
      when v_provider in ('home') then 'shop_to_home'
      else 'shop_to_home'
    end
  )));

  if v_modality in ('hand', 'mao', 'mão') then
    return 0;
  end if;
  if v_modality not in ('shop_to_shop', 'shop_to_home') then
    v_modality := case when v_ref is not null then 'shop_to_shop' else 'shop_to_home' end;
  end if;

  if v_modality = 'shop_to_shop' and v_ref is null then
    raise exception 'pickup_point_required' using errcode = '22023';
  end if;

  v_trust_delivery_weight :=
    v_role = 'service_role'
    or coalesce(current_setting('batata.allow_shipping_override', true), '') = '1';

  v_agg := public.batata_commerce_aggregate_lines_weight(p_lines);
  if coalesce((v_agg->>'ok')::boolean, false) is true then
    v_kg := (v_agg->>'total_kg')::numeric;
    v_band := v_agg->>'band';
  elsif v_trust_delivery_weight then
    v_kg := nullif(trim(coalesce(p_delivery->>'shipping_weight_kg', '')), '')::numeric;
    v_band := nullif(trim(coalesce(p_delivery->>'shipping_weight_band', '')), '');
    if v_kg is null and v_band is null then
      raise exception 'weight_required' using errcode = '22023';
    end if;
  else
    raise exception '%', coalesce(v_agg->>'message', v_agg->>'error', 'weight_required')
      using errcode = '22023';
  end if;

  -- Sem fallback 2 kg.
  v_quote := public.batata_dpd_quote_shipping(v_modality, v_kg, v_band, false);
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

-- Seal: mesma regra de modality + peso; sem inventar 2 kg.
create or replace function public.batata_commerce_seal_attempt_orders_shipping(
  p_attempt_id uuid
)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_att record;
  v_ship int;
  v_kg numeric;
  v_band text;
  v_mod text;
  v_lines jsonb := '[]'::jsonb;
  v_agg jsonb;
  v_method text;
  v_provider text;
begin
  select * into v_att
  from public.commerce_checkout_attempts
  where id = p_attempt_id;
  if not found then
    return;
  end if;

  v_ship := coalesce(v_att.shipping_cents, 0);
  v_method := lower(trim(coalesce(v_att.shipping_method, '')));
  v_provider := lower(trim(coalesce(v_att.delivery_point_provider, '')));

  if v_method like '%mão%' or v_method like '%mao%' or v_method like '%hand%' then
    v_mod := 'hand';
  elsif nullif(trim(coalesce(v_att.delivery_point_ref, '')), '') is not null then
    v_mod := 'shop_to_shop';
  elsif v_provider = 'home' then
    v_mod := 'shop_to_home';
  else
    -- ZIP223: sem PUDO → casa (nunca ambos os ramos S2S).
    v_mod := 'shop_to_home';
  end if;

  if v_mod = 'hand' then
    update public.orders o
    set
      shipping_cents_charged = 0,
      shipping_modality = 'hand',
      dpd_service = 'hand'
    where o.checkout_attempt_id = p_attempt_id;
    return;
  end if;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'product_id', o.product_id,
      'quantity', greatest(1, coalesce(o.quantity, 1))
    )
  ), '[]'::jsonb)
    into v_lines
  from public.orders o
  where o.checkout_attempt_id = p_attempt_id
    and o.product_id is not null;

  v_agg := public.batata_commerce_aggregate_lines_weight(v_lines);
  if coalesce((v_agg->>'ok')::boolean, false) is not true then
    raise exception '%', coalesce(v_agg->>'message', v_agg->>'error', 'weight_required')
      using errcode = '22023';
  end if;

  v_kg := (v_agg->>'total_kg')::numeric;
  v_band := v_agg->>'band';

  update public.orders o
  set
    shipping_cents_charged = v_ship,
    shipping_weight_kg = coalesce(o.shipping_weight_kg, v_kg),
    shipping_weight_charged_kg = coalesce(o.shipping_weight_charged_kg, v_kg),
    shipping_weight_band = coalesce(o.shipping_weight_band, v_band),
    shipping_weight_charged_band = coalesce(o.shipping_weight_charged_band, v_band),
    -- Forçar modality coerente com attempt (não preservar S2S errado).
    shipping_modality = v_mod,
    dpd_service = v_mod,
    delivery_point_ref = case
      when v_mod = 'shop_to_shop' then coalesce(o.delivery_point_ref, v_att.delivery_point_ref)
      else null
    end
  where o.checkout_attempt_id = p_attempt_id;
end;
$function$;

revoke all on function public.batata_commerce_seal_attempt_orders_shipping(uuid)
  from public, anon;
grant execute on function public.batata_commerce_seal_attempt_orders_shipping(uuid)
  to service_role, authenticated;

notify pgrst, 'reload schema';
