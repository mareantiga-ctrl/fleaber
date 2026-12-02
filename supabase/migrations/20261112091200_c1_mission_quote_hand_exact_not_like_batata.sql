-- C1 mission · quote hand exact (no LIKE)

CREATE OR REPLACE FUNCTION public.batata_commerce_quote_shipping_cents(p_shipping_method text, p_lines jsonb DEFAULT NULL::jsonb, p_delivery jsonb DEFAULT NULL::jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
  -- Exact hand only (P2-D3-006: no LIKE substring)
  if m in (
    'hand', 'mao', 'mão', 'entrega_mao', 'entrega_mão',
    'entrega em mao', 'entrega em mão',
    'entrega em mão (€0.00)', 'entrega em mao (€0.00)'
  ) then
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
    p_delivery->>'delivery_point_ref', p_delivery->>'point_ref', ''
  )), '');
  v_provider := lower(trim(coalesce(p_delivery->>'delivery_point_provider', '')));

  v_modality := lower(trim(coalesce(
    nullif(p_delivery->>'shipping_modality', ''),
    nullif(p_delivery->>'dpd_service', ''),
    case
      when v_ref is not null then 'shop_to_shop'
      when v_provider = 'home' then 'shop_to_home'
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
$function$

