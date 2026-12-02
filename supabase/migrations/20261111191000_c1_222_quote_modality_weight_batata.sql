-- SUPERSEDED BY ZIP224 — NÃO aplicar; ver tool/reports/224-fecho/APPLY_ORDER.md
-- SUPERSEDED BY ZIP223 — não aplicar isoladamente; usar migrations 2026111120*.sql (+ dispute/truncate de 193000 se ainda necessário).
-- ZIP222 / D3-F-004 / D3-F-005 — PREPARADO; NÃO aplicar em PROD sem autorização.
-- 1) Inferir shop_to_home quando não há PUDO (em vez de default duplo shop_to_shop).
-- 2) Sem fallback silencioso de 2 kg — weight_required falha de forma segura.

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
  v_allow_override boolean := false;
  v_trust_delivery_weight boolean := false;
  v_role text := coalesce(auth.role(), '');
begin
  if m = '' then
    raise exception 'invalid_shipping_method' using errcode = '22023';
  end if;

  v_allow_override :=
    v_role = 'service_role'
    or coalesce(current_setting('batata.allow_shipping_override', true), '') = '1'
    or coalesce(current_setting('batata.commerce_engine', true), '') = '1';

  if m like '%mão%' or m like '%mao%' or m like '%hand%' then
    return 0;
  end if;

  -- Carrier legado sem DPD quote: manter helper antigo só se não for DPD.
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

  v_modality := lower(trim(coalesce(
    nullif(p_delivery->>'shipping_modality', ''),
    nullif(p_delivery->>'dpd_service', ''),
    case when v_ref is not null then 'shop_to_shop' else 'shop_to_home' end
  )));

  if v_modality in ('hand', 'mao', 'mão') then
    return 0;
  end if;
  if v_modality not in ('shop_to_shop', 'shop_to_home') then
    v_modality := case when v_ref is not null then 'shop_to_shop' else 'shop_to_home' end;
  end if;

  -- Pickup sem PUDO → falha explícita (já em 216).
  if v_modality = 'shop_to_shop' and v_ref is null then
    raise exception 'pickup_point_required' using errcode = '22023';
  end if;

  v_trust_delivery_weight :=
    v_role = 'service_role'
    or coalesce(current_setting('batata.allow_shipping_override', true), '') = '1';

  select max(p.shipping_weight_kg)
    into v_kg
  from jsonb_array_elements(coalesce(p_lines, '[]'::jsonb)) e
  join public.products p
    on p.id = nullif(trim(coalesce(e->>'product_id', '')), '')::uuid
  where p.shipping_weight_kg is not null;

  if v_kg is null and v_trust_delivery_weight then
    v_kg := nullif(trim(coalesce(p_delivery->>'shipping_weight_kg', '')), '')::numeric;
    v_band := nullif(trim(coalesce(p_delivery->>'shipping_weight_band', '')), '');
  else
    v_band := null;
  end if;

  -- D3-F-005: sem default 2 kg.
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

notify pgrst, 'reload schema';
