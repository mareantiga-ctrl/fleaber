CREATE OR REPLACE FUNCTION public.batata_bundle_quote_fingerprint(p_product_ids uuid[])
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_parts text[] := array[]::text[];
  v_pid uuid;
  v_price numeric;
  v_sold boolean;
  v_listed boolean;
  v_qty int;
begin
  if p_product_ids is null or coalesce(array_length(p_product_ids, 1), 0) < 1 then
    return '';
  end if;
  for v_pid, v_qty in
    select x.pid, count(*)::int
    from unnest(p_product_ids) as x(pid)
    group by x.pid
    order by x.pid
  loop
    select p.price, coalesce(p.is_sold, false), coalesce(p.list_on_marketplace, false)
      into v_price, v_sold, v_listed
    from public.products p where p.id = v_pid;
    v_parts := array_append(
      v_parts,
      v_pid::text || ':' || coalesce(v_qty, 0)::text || ':' ||
      coalesce(to_char(v_price, 'FM999999990.00'), 'x') || ':' ||
      case when v_sold then 'S' else 'A' end || case when v_listed then 'L' else 'U' end
    );
  end loop;
  return encode(digest(array_to_string(v_parts, '|'), 'sha256'), 'hex');
end;
$function$
