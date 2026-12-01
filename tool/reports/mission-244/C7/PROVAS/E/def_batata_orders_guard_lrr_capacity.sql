CREATE OR REPLACE FUNCTION public.batata_orders_guard_lrr_capacity()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_cap int := 0;
  v_used int := 0;
  v_need int := 0;
  v_st text;
begin
  if v_role = 'service_role'
     or coalesce(current_setting('batata.commerce_engine', true), '') = '1'
     or coalesce(current_setting('batata.allow_internal_order_cols', true), '') = '1' then
    return NEW;
  end if;

  if NEW.live_item_id is null or NEW.buyer_id is null then
    return NEW;
  end if;

  v_st := lower(trim(coalesce(NEW.status, '')));
  if not public.batata_order_status_holds_product_qty(v_st)
     and v_st not in ('reserva_pendente', 'pendente', 'aguarda_pagamento') then
    return NEW;
  end if;

  select coalesce(sum(greatest(coalesce(r.requested_qty, 1), 1)), 0)::int
    into v_cap
  from public.live_reservation_requests r
  where r.live_item_id = NEW.live_item_id
    and r.buyer_id = NEW.buyer_id
    and r.status = 'accepted'
    and coalesce(r.request_kind, '') is distinct from 'bag_hold_none';

  -- Sem LRR accepted: não aplicar este tecto (fluxo marketplace normal)
  if v_cap < 1 then
    return NEW;
  end if;

  select coalesce(sum(greatest(coalesce(o.quantity, 1), 1)), 0)::int
    into v_used
  from public.orders o
  where o.live_item_id = NEW.live_item_id
    and o.buyer_id = NEW.buyer_id
    and (TG_OP = 'INSERT' or o.id is distinct from NEW.id)
    and coalesce(o.status, '') not in (
      'cancelado', 'cancelled', 'rejected', 'expired'
    )
    and (
      public.batata_order_status_holds_product_qty(o.status)
      or lower(trim(coalesce(o.status, ''))) in (
        'reserva_pendente', 'pendente', 'aguarda_pagamento'
      )
    );

  v_need := greatest(coalesce(NEW.quantity, 1), 1);
  if v_used + v_need > v_cap then
    raise exception 'order_lrr_capacity_exceeded' using errcode = '23514';
  end if;

  return NEW;
end;
$function$
