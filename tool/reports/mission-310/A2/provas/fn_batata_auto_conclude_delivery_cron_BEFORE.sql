CREATE OR REPLACE FUNCTION public.batata_auto_conclude_delivery_cron(p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  r record;
  v_n int := 0;
  v_lim int := greatest(1, least(coalesce(p_limit, 50), 200));
begin
  -- Engine / cron context (no JWT).
  perform set_config('batata.allow_internal_order_cols', '1', true);
  perform set_config('batata.allow_order_status_transition', '1', true);

  for r in
    select o.id
    from public.orders o
    where (
        (
          public.batata_shipping_method_is_hand(coalesce(o.shipping_method, ''))
          and lower(coalesce(o.status, '')) = 'enviado'
          and coalesce(o.shipped_at, o.updated_at, o.created_at)
              < timezone('utc', now()) - interval '3 days'
        )
        or (
          lower(coalesce(o.status, '')) = 'entregue'
          and coalesce(o.delivered_at, o.updated_at, o.created_at)
              < timezone('utc', now()) - interval '7 days'
        )
      )
      and o.wallet_release_processed_at is null
      and coalesce(nullif(trim(o.stripe_refund_id), ''), '') = ''
    order by o.created_at
    limit v_lim
  loop
    update public.orders
    set status = 'concluido',
        delivered_at = coalesce(delivered_at, timezone('utc', now()))
    where id = r.id
      and lower(coalesce(status, '')) in ('enviado', 'entregue');
    if found then
      v_n := v_n + 1;
    end if;
  end loop;

  return jsonb_build_object('ok', true, 'concluded', v_n);
end;
$function$
