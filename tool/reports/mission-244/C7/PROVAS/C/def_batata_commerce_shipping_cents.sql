CREATE OR REPLACE FUNCTION public.batata_commerce_shipping_cents(p_method text)
 RETURNS integer
 LANGUAGE plpgsql
 IMMUTABLE
AS $function$
declare
  m text := lower(trim(coalesce(p_method, '')));
begin
  if m = '' then
    raise exception 'invalid_shipping_method' using errcode = '22023';
  end if;

  -- Entrega em mão apenas
  if m in (
    'hand', 'mao', 'mão', 'entrega_mao', 'entrega_mão',
    'entrega em mao', 'entrega em mão',
    'entrega em mão (€0.00)', 'entrega em mao (€0.00)'
  ) then
    return 0;
  end if;

  -- Pickup / S2S: sem peso neste helper → exigir quote com ponto (não 0 ¢ silencioso)
  if m in (
    'pickup', 'levantamento', 'shop_to_shop', 's2s', 'pudo', 'dpd_pickup'
  ) or m like '%pickup%' or m like '%levantamento%' or m like '%shop_to_shop%' then
    raise exception 'pickup_point_required' using errcode = '22023';
  end if;

  if m in (
    'carrier', 'transportadora', 'ctt', 'correios', 'dpd', 'envio dpd',
    'shop_to_home', 's2h', 'home',
    'envio transportadora (€3.50)', 'envio transportadora (€3,50)'
  ) or m like '%transportadora%' or m like '%carrier%' or m like '%dpd%'
     or m like '%shop_to_home%' then
    return 350;
  end if;

  raise exception 'invalid_shipping_method' using errcode = '22023';
end;
$function$
