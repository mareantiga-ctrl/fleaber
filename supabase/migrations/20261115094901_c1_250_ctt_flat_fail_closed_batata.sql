-- C1 Mission 250.1 — C245-F-003 / F-004 / F-020 (minimal)
-- Root: ctt/correios aliases shared the carrier flat-350 branch.
-- Fix: reject ctt/correios with invalid_shipping_method.
-- Hand=0 and other carrier/home aliases unchanged (BATATA: no broader shipping rewrite).

create or replace function public.batata_commerce_shipping_cents(p_method text)
returns integer
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  m text := lower(trim(coalesce(p_method, '')));
begin
  if m = '' then
    raise exception 'invalid_shipping_method' using errcode = '22023';
  end if;

  if m in (
    'hand', 'mao', 'mão', 'entrega_mao', 'entrega_mão',
    'entrega em mao', 'entrega em mão',
    'entrega em mão (€0.00)', 'entrega em mao (€0.00)'
  ) or m like 'entrega em m_o%' then
    return 0;
  end if;

  -- Pickup / S2S — not free via this helper
  if m in (
    'pickup', 'levantamento', 'shop_to_shop', 's2s', 'pudo', 'dpd_pickup'
  ) or m like '%pickup%' or m like '%levantamento%' or m like '%shop_to_shop%' then
    raise exception 'invalid_shipping_method' using errcode = '22023';
  end if;

  -- ZIP250.1: CTT/Correios legado — fail closed (was flat 350¢ bypass)
  if m in ('ctt', 'correios')
     or m like '% ctt%'
     or m like 'ctt %'
     or m like '%correios%' then
    raise exception 'invalid_shipping_method' using errcode = '22023';
  end if;

  if m in (
    'carrier', 'transportadora', 'dpd', 'envio dpd',
    'shop_to_home', 's2h', 'home'
  ) or m like '%transportadora%'
     or m like '%shop_to_home%' then
    return 350;
  end if;

  raise exception 'invalid_shipping_method' using errcode = '22023';
end;
$$;

comment on function public.batata_commerce_shipping_cents(text) is
  'Hand=0; ctt/correios fail-closed (250.1); carrier/home flat 350 legacy helper';

notify pgrst, 'reload schema';
