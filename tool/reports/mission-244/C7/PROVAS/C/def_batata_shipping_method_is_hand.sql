CREATE OR REPLACE FUNCTION public.batata_shipping_method_is_hand(p_method text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select lower(trim(coalesce(p_method, ''))) in (
    'hand', 'mao', 'mão',
    'entrega_mao', 'entrega_mão',
    'entrega em mao', 'entrega em mão',
    'entrega em mão (€0.00)', 'entrega em mao (€0.00)',
    'entrega em mão (0,00 €)', 'entrega em mao (0,00 €)'
  );
$function$
