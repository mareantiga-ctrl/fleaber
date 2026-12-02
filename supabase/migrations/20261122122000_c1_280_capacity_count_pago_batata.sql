-- Mission 280 / A2-F01 follow-up
-- batata_order_status_holds_product_qty excludes 'pago' (by design for marketplace stock).
-- live_item unique capacity must still count pago/fulfilled peers.

begin;

create or replace function public.batata_orders_guard_product_hold_capacity()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_new text;
  v_old text;
  v_need int;
  v_check jsonb;
  v_avail int := 0;
  v_li_status text;
  v_li_qty int := 1;
  v_li_used int := 0;
  v_bypass text;
begin
  begin
    v_bypass := current_setting('batata.allow_capacity_bypass', true);
  exception when others then
    v_bypass := '';
  end;
  if coalesce(v_bypass, '') = '1' then
    return NEW;
  end if;

  if NEW.live_item_id is not null then
    perform pg_advisory_xact_lock(
      ('x' || substr(md5(NEW.live_item_id::text), 1, 16))::bit(64)::bigint
    );

    select
      lower(trim(coalesce(li.status, ''))),
      greatest(coalesce(li.quantity, 1), 1)
    into v_li_status, v_li_qty
    from public.live_items li where li.id = NEW.live_item_id;

    begin
      v_avail := coalesce(
        (public.batata_live_item_stock(NEW.live_item_id)->>'available_qty')::int,
        v_li_qty
      );
    exception when others then
      v_avail := v_li_qty;
    end;
    if v_avail > 0 then
      v_li_qty := least(v_li_qty, v_avail);
    end if;

    v_new := lower(trim(coalesce(NEW.status, '')));
    v_need := greatest(coalesce(NEW.quantity, 1), 1);

    if v_new in (
         'pago', 'enviado', 'entregue', 'concluido', 'recebido',
         'reserva_pendente', 'pendente', 'aguarda_pagamento',
         'aguarda_confirmacao', 'reservado'
       )
       or public.batata_order_status_holds_product_qty(v_new)
       or TG_OP = 'INSERT' then
      select coalesce(sum(greatest(coalesce(o.quantity, 1), 1)), 0)::int
        into v_li_used
      from public.orders o
      where o.live_item_id = NEW.live_item_id
        and (TG_OP = 'INSERT' or o.id is distinct from NEW.id)
        and lower(trim(coalesce(o.status, ''))) in (
          'pago', 'enviado', 'entregue', 'concluido', 'recebido',
          'reserva_pendente', 'pendente', 'aguarda_pagamento',
          'aguarda_confirmacao', 'reservado'
        );

      if v_li_status in ('sold', 'reserved_full')
         or (v_li_used + v_need) > v_li_qty then
        if TG_OP = 'UPDATE'
           and v_new is not distinct from lower(trim(coalesce(OLD.status, '')))
           and NEW.live_item_id is not distinct from OLD.live_item_id
           and greatest(coalesce(NEW.quantity, 1), 1)
               <= greatest(coalesce(OLD.quantity, 1), 1) then
          null;
        else
          raise exception 'order_live_item_exhausted' using errcode = '23514';
        end if;
      end if;
    end if;
  end if;

  if NEW.product_id is null then
    return NEW;
  end if;

  v_new := lower(trim(coalesce(NEW.status, '')));
  v_old := case when TG_OP = 'UPDATE'
    then lower(trim(coalesce(OLD.status, '')))
    else '' end;

  if not public.batata_order_status_holds_product_qty(v_new) then
    return NEW;
  end if;

  if TG_OP = 'UPDATE'
     and public.batata_order_status_holds_product_qty(v_old)
     and v_new is not distinct from v_old
     and NEW.product_id is not distinct from OLD.product_id
     and greatest(coalesce(NEW.quantity, 1), 1)
         <= greatest(coalesce(OLD.quantity, 1), 1) then
    return NEW;
  end if;

  v_need := greatest(coalesce(NEW.quantity, 1), 1);
  v_check := public.batata_product_checkout_available(
    NEW.product_id,
    NEW.id,
    v_need
  );

  if coalesce((v_check->>'ok')::boolean, false) is not true then
    raise exception 'order_hold_exceeds_stock' using errcode = '23514';
  end if;

  return NEW;
end;
$function$;

comment on function public.batata_orders_guard_product_hold_capacity() is
  '280.1: service_role + count pago peers for live_item capacity; GUC allow_capacity_bypass heal only.';

commit;
