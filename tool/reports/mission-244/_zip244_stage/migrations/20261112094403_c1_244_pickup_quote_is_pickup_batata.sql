-- C1 ZIP 244 / P1 F-243-01 (+ F-243-02 small)
-- Root: batata_commerce_quote_shipping_cents (94400) routes pickup/levantamento
-- to batata_commerce_shipping_cents → blind pickup_point_required even when
-- delivery_point_ref (PUDO) is present. is_pickup helper unused.
-- Fix: is_pickup OR pickup/levantamento → DPD shop_to_shop path requiring ref.
-- F-243-02 (small): carrier without modality/ref/home provider → missing_modality
-- instead of silent shop_to_home default.

create or replace function public.batata_commerce_quote_shipping_cents(
  p_shipping_method text,
  p_lines jsonb default null::jsonb,
  p_delivery jsonb default null::jsonb
)
returns integer
language plpgsql
stable
security definer
set search_path to 'public'
as $function$
declare
  m text := lower(trim(coalesce(p_shipping_method, '')));
  v_is_pickup boolean := false;
  v_modality text;
  v_modality_claim text;
  v_kg numeric;
  v_band text;
  v_quote jsonb;
  v_cents int;
  v_ref text;
  v_agg jsonb;
  v_role text := coalesce(auth.role(), '');
  v_trust_delivery_weight boolean := false;
  v_provider text;
  v_has_modality_claim boolean := false;
begin
  if m = '' then
    raise exception 'invalid_shipping_method' using errcode = '22023';
  end if;

  v_is_pickup := public.batata_shipping_method_is_pickup(p_shipping_method);

  -- Free/hand shipping ONLY when shipping_method is hand (C243-F-019/020).
  -- Never trust p_delivery.shipping_modality / dpd_service alone for €0.
  if public.batata_shipping_method_is_hand(p_shipping_method) then
    return 0;
  end if;

  -- Delivery claims hand but method is not hand → mismatch (buyer inject).
  v_modality_claim := lower(trim(coalesce(
    nullif(p_delivery->>'shipping_modality', ''),
    nullif(p_delivery->>'dpd_service', ''),
    ''
  )));
  v_has_modality_claim := v_modality_claim <> '';
  if v_modality_claim in ('hand', 'mao', 'mão') then
    raise exception 'modality_method_mismatch' using errcode = '22023';
  end if;

  -- Non-carrier / non-envio / non-pickup: legacy flat path.
  -- Pickup must NOT fall through to shipping_cents (F-243-01).
  if not v_is_pickup
     and m not like '%dpd%'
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

  -- Pickup / levantamento / PUDO method → always shop_to_shop; require point.
  if v_is_pickup then
    v_modality := 'shop_to_shop';
    if v_ref is null then
      raise exception 'pickup_point_required' using errcode = '22023';
    end if;
  else
    -- Carrier/DPD: resolve modality; no silent S2H when claim absent (F-243-02).
    if v_has_modality_claim then
      v_modality := v_modality_claim;
    elsif v_ref is not null then
      v_modality := 'shop_to_shop';
    elsif v_provider = 'home' then
      v_modality := 'shop_to_home';
    else
      raise exception 'missing_modality' using errcode = '22023';
    end if;

    -- Hand modality already rejected above when method ≠ hand.
    if v_modality not in ('shop_to_shop', 'shop_to_home') then
      if v_ref is not null then
        v_modality := 'shop_to_shop';
      elsif v_provider = 'home' then
        v_modality := 'shop_to_home';
      else
        raise exception 'missing_modality' using errcode = '22023';
      end if;
    end if;

    if v_modality = 'shop_to_shop' and v_ref is null then
      raise exception 'pickup_point_required' using errcode = '22023';
    end if;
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
$function$;

comment on function public.batata_commerce_quote_shipping_cents(text, jsonb, jsonb) is
  'ZIP244 F-243-01/02: pickup→DPD S2S+ref; carrier without modality→missing_modality';

notify pgrst, 'reload schema';
