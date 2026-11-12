CREATE OR REPLACE FUNCTION public.batata_commerce_protection_fee_cents(p_items_cents integer, p_shipping_cents integer)
 RETURNS integer
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select greatest(
    0,
    round(65 + 0.05 * (greatest(coalesce(p_items_cents, 0), 0)
                       + greatest(coalesce(p_shipping_cents, 0), 0)))::int
  );
$function$
