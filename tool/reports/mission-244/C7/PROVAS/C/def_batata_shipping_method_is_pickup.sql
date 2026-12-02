CREATE OR REPLACE FUNCTION public.batata_shipping_method_is_pickup(p_method text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select
    lower(trim(coalesce(p_method, ''))) in (
      'pickup', 'levantamento', 'dpd_pickup', 'shop_to_shop', 's2s', 'pudo',
      'recolha', 'ponto de recolha', 'ponto_recolha'
    )
    or lower(trim(coalesce(p_method, ''))) like '%pickup%'
    or lower(trim(coalesce(p_method, ''))) like '%levantamento%'
    or lower(trim(coalesce(p_method, ''))) like '%shop_to_shop%';
$function$
