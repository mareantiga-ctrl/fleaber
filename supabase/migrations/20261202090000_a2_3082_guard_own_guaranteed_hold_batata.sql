-- PROPOSTA A2-308.2 (NAO APLICADA EM PROD) — F-A2-3082-001
-- Titular de reserva GUARANTEED (lrr accepted) nao consegue criar a propria encomenda de checkout:
--   batata_live_item_stock().available_qty ja desconta a reserva accepted do proprio titular
--   -> v_avail = 0 -> v_li_qty := least(v_li_qty, 0) = 0 -> order_live_item_exhausted.
-- Origem: A2-308.1 P06 (mig 20261202082000) tirou o `if v_avail > 0`.
-- Correccao minima: manter fail-closed do 308.1 (leitura de stock falhada => 23514; terceiros com
-- available=0 continuam bloqueados) mas NAO re-limitar quando o comprador tem reserva accepted
-- (nao expirada) que cobre a sua propria quantidade total no item (encomendas existentes + esta).
-- Soft-hold NAO tocado: lrr pending continua a nao contar.
-- Camada 2 (produto): batata_product_held_qty conta a lrr accepted do titular; no INSERT da encomenda do titular`n--   batata_product_checkout_available(...) volta a contar o mesmo stock (dupla contagem) -> order_hold_exceeds_stock`n--   quando a reserva cobre as ultimas unidades. Patch: titular com lrr accepted do mesmo produto que cobre`n--   (encomendas proprias activas + esta) nao e bloqueado pela sua propria reserva.`n-- Aplicar so com autorizacao (BATATA). Reverter = reaplicar mig 20261202082000.

CREATE OR REPLACE FUNCTION public.batata_orders_guard_product_hold_capacity()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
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
  v_own_hold int := 0;
  v_own_used int := 0;
  v_own_hold_prod int := 0;
  v_own_used_prod int := 0;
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
      v_check := public.batata_live_item_stock(NEW.live_item_id);
      if coalesce((v_check->>'ok')::boolean, false) is not true then
        raise exception 'live_stock_check_failed' using errcode = '23514';
      end if;
      v_avail := coalesce((v_check->>'available_qty')::int, 0);
    exception
      when sqlstate '23514' then
        raise;
      when others then
        raise exception 'live_stock_check_failed' using errcode = '23514';
    end;

    v_new := lower(trim(coalesce(NEW.status, '')));
    v_need := greatest(coalesce(NEW.quantity, 1), 1);

    -- A2-308.2: reserva garantida do PROPRIO comprador ja esta descontada em available_qty.
    v_own_hold := 0;
    v_own_used := 0;
    if NEW.buyer_id is not null then
      select coalesce(sum(greatest(coalesce(r.requested_qty, 1), 1)), 0)::int
        into v_own_hold
      from public.live_reservation_requests r
      where r.live_item_id = NEW.live_item_id
        and r.buyer_id = NEW.buyer_id
        and r.status = 'accepted'
        and (r.expires_at is null or r.expires_at > timezone('utc', now()));

      select coalesce(sum(greatest(coalesce(o.quantity, 1), 1)), 0)::int
        into v_own_used
      from public.orders o
      where o.live_item_id = NEW.live_item_id
        and o.buyer_id = NEW.buyer_id
        and (TG_OP = 'INSERT' or o.id is distinct from NEW.id)
        and lower(trim(coalesce(o.status, ''))) in (
          'pago', 'enviado', 'entregue', 'concluido', 'recebido',
          'reserva_pendente', 'pendente', 'aguarda_pagamento',
          'aguarda_confirmacao', 'reservado'
        );
    end if;

    if v_own_hold >= (v_own_used + v_need) then
      null; -- titular coberto pela propria reserva garantida: tecto = quantidade fisica do item
    else
      -- Include 0: available=0 must cap (308.1 fail-closed para terceiros)
      v_li_qty := least(v_li_qty, greatest(v_avail, 0));
    end if;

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
    -- A2-308.2 camada produto: a lrr accepted do PROPRIO comprador (mesmo produto) ja esta em held_qty;
    -- o INSERT da sua encomenda voltaria a contar o mesmo stock (dupla contagem).
    v_own_hold_prod := 0;
    v_own_used_prod := 0;
    if NEW.buyer_id is not null then
      select coalesce(sum(greatest(coalesce(r.requested_qty, 1), 1)), 0)::int
        into v_own_hold_prod
      from public.live_reservation_requests r
      join public.live_items li on li.id = r.live_item_id
      where r.buyer_id = NEW.buyer_id
        and r.status = 'accepted'
        and (r.expires_at is null or r.expires_at > timezone('utc', now()))
        and coalesce(li.product_id, li.checkout_product_id) = NEW.product_id;

      select coalesce(sum(greatest(coalesce(o.quantity, 1), 1)), 0)::int
        into v_own_used_prod
      from public.orders o
      where o.product_id = NEW.product_id
        and o.buyer_id = NEW.buyer_id
        and (TG_OP = 'INSERT' or o.id is distinct from NEW.id)
        and lower(trim(coalesce(o.status, ''))) in (
          'reserva_pendente', 'pendente', 'aguarda_pagamento',
          'aguarda_confirmacao', 'reservado'
        );
    end if;
    if v_own_hold_prod >= (v_own_used_prod + v_need) then
      return NEW;
    end if;
    raise exception 'order_hold_exceeds_stock' using errcode = '23514';
  end if;

  return NEW;
end;
$function$;

