-- C1 mission · C7 F-043/F-044
-- Modalidades:
--   hand / mão → 0 ¢
--   pickup / levantamento / shop_to_shop → NÃO são mão; não devolver 0 genérico.
--   carrier/dpd/home → bandas/legado 350 (peso real via quote).
-- Quote shop_to_shop continua a usar rates DPD; este helper não pode mapear pickup→0.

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
$function$;

revoke all on function public.batata_commerce_shipping_cents(text)
  from public;
grant execute on function public.batata_commerce_shipping_cents(text)
  to anon, authenticated, service_role;
