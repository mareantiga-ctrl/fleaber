-- C1: is_sealed = known modality codes (hand ∪ pickup ∪ home/carrier), not «pickup=mão».
-- Align with is_hand / is_pickup helpers from 93100.

begin;

create or replace function public.batata_shipping_method_is_sealed(p_method text)
returns boolean
language plpgsql
immutable
as $function$
declare
  m text := lower(trim(coalesce(p_method, '')));
begin
  if m = '' then
    return false;
  end if;
  if public.batata_shipping_method_is_hand(m) then
    return true;
  end if;
  if public.batata_shipping_method_is_pickup(m) then
    return true;
  end if;
  -- Home / carrier / legacy labels
  if m in (
    'carrier', 'transportadora', 'dpd', 'envio dpd',
    'shop_to_home', 's2h', 'home',
    'ctt', 'correios',
    'envio transportadora (€3.50)', 'envio transportadora (€3,50)',
    'envio transportadora (3,50 €)',
    'envio dpd (3,50 €)', 'envio dpd (€3.50)', 'envio dpd (€3,50)'
  ) then
    return true;
  end if;
  if m like 'envio transportadora%' or m like 'envio dpd%' then
    return true;
  end if;
  return false;
end;
$function$;

grant execute on function public.batata_shipping_method_is_sealed(text)
  to anon, authenticated, service_role;

commit;
