-- BATATA ZIP 198 — P0 0221 (follow-up)
-- PROD guard_authority still forced NEW.status='pending' on every buyer INSERT,
-- ignoring batata.commerce_engine. Combined with qty engine only counting
-- status=accepted, concurrent GUARANTEED oversold stock.
-- Surgical: keep PROD guard extras; allow engine guaranteed+accepted inserts.

create or replace function public.batata_live_reservation_guard_authority()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_is_seller boolean := false;
  v_avail int := 0;
  v_item_qty int := 0;
  v_new_consumes boolean := false;
  v_old_consumes boolean := false;
  v_need_capacity boolean := false;
  v_live_id uuid;
  v_item_live_id uuid;
  v_live_owner uuid;
  v_paid_order uuid;
  v_new_st text;
  v_old_st text;
  v_engine boolean := coalesce(current_setting('batata.commerce_engine', true), '') = '1';
begin
  if v_role is distinct from 'authenticated' or v_uid is null then
    return NEW;
  end if;

  if NEW.requested_qty is null or NEW.requested_qty < 1 then
    raise exception 'invalid_requested_qty' using errcode = '23514';
  end if;

  NEW.status := public.batata_live_reservation_status_canonical(NEW.status);
  v_new_st := lower(trim(coalesce(NEW.status, '')));
  v_old_st := case
    when TG_OP = 'UPDATE' then lower(trim(coalesce(OLD.status, '')))
    else ''
  end;

  if NEW.live_item_id is not null then
    select li.live_id into v_item_live_id
    from public.live_items li where li.id = NEW.live_item_id limit 1;
    if v_item_live_id is null then
      raise exception 'live_item_not_found' using errcode = '23503';
    end if;
    if NEW.live_id is not null and NEW.live_id is distinct from v_item_live_id then
      raise exception 'live_item_live_mismatch' using errcode = '42501';
    end if;
    NEW.live_id := coalesce(NEW.live_id, v_item_live_id);
  end if;

  v_live_id := NEW.live_id;
  select coalesce(l.seller_id, l.vendedor_id) into v_live_owner
  from public.lives l where l.id = v_live_id limit 1;
  if v_live_owner is not null then
    NEW.seller_id := v_live_owner;
  end if;

  v_new_consumes := public.batata_live_reservation_status_consumes_capacity(NEW.status);
  v_old_consumes := case
    when TG_OP = 'UPDATE' then public.batata_live_reservation_status_consumes_capacity(OLD.status)
    else false
  end;

  if v_live_id is not null and v_new_consumes
     and (TG_OP = 'INSERT' or not v_old_consumes) then
    if public.batata_live_is_draft(v_live_id) and not public.batata_is_admin() then
      raise exception 'live_not_public' using errcode = '42501';
    end if;
    if not public.batata_live_is_broadcasting(v_live_id)
       and not (public.batata_live_is_draft(v_live_id) and public.batata_is_admin()) then
      raise exception 'live_ended' using errcode = '42501';
    end if;
  end if;

  v_is_seller :=
    (v_live_owner is not null and v_live_owner = v_uid)
    or (
      v_live_owner is not null
      and public.batata_staff_has_permission(v_live_owner, 'can_manage_reservations')
    );

  if TG_OP = 'INSERT' then
    if not v_is_seller then
      NEW.buyer_id := coalesce(NEW.buyer_id, v_uid);
      if NEW.buyer_id is distinct from v_uid then
        raise exception 'reservation_buyer_mismatch' using errcode = '42501';
      end if;

      -- Commerce engine: persist guaranteed+accepted so qty engine blocks stock.
      if v_engine
         and lower(trim(coalesce(NEW.request_kind, ''))) = 'guaranteed'
         and v_new_st = 'accepted' then
        if NEW.requested_qty > 99 then
          raise exception 'invalid_requested_qty' using errcode = '23514';
        end if;
        if v_new_consumes then
          perform pg_advisory_xact_lock(hashtext(NEW.live_item_id::text || ':live_res_cap'));
          v_avail := public.batata_live_reservation_accept_available(NEW.live_item_id, null);
          if NEW.requested_qty > v_avail then
            raise exception 'qty_exceeds_stock' using errcode = '23514';
          end if;
        end if;
        return NEW;
      end if;

      -- Direct client insert: always pending (anti-forge)
      NEW.status := 'pending';
      if lower(trim(coalesce(NEW.request_kind, ''))) = 'guaranteed' then
        NEW.request_kind := 'approval_pending';
      end if;
      v_item_qty := coalesce(public.batata_live_item_total_qty(NEW.live_item_id), 0);
      if v_item_qty < 1 then v_item_qty := 1; end if;
      if NEW.requested_qty > v_item_qty then NEW.requested_qty := v_item_qty; end if;
      if NEW.requested_qty > 20 then NEW.requested_qty := 20; end if;
      return NEW;
    end if;
    if NEW.requested_qty > 99 then
      raise exception 'invalid_requested_qty' using errcode = '23514';
    end if;
    if v_new_st = 'converted' then
      raise exception 'convert_requires_paid_order' using errcode = '42501';
    end if;
    if v_new_consumes then
      perform pg_advisory_xact_lock(hashtext(NEW.live_item_id::text || ':live_res_cap'));
      v_avail := public.batata_live_reservation_accept_available(NEW.live_item_id, null);
      if NEW.requested_qty > v_avail then
        raise exception 'qty_exceeds_stock' using errcode = '23514';
      end if;
    end if;
    return NEW;
  end if;

  if not v_is_seller and NEW.buyer_id = v_uid then
    -- Allow commerce engine cancel/expire of own guaranteed hold.
    if v_engine
       and v_old_st = 'accepted'
       and v_new_st in ('cancelled', 'rejected', 'expired') then
      return NEW;
    end if;
    if NEW.status is distinct from public.batata_live_reservation_status_canonical(OLD.status) then
      NEW.status := public.batata_live_reservation_status_canonical(OLD.status);
    end if;
    if NEW.requested_qty is distinct from OLD.requested_qty then
      NEW.requested_qty := OLD.requested_qty;
    end if;
    NEW.seller_id := OLD.seller_id;
    return NEW;
  end if;

  if v_new_consumes and not v_old_consumes then
    if not v_is_seller then
      raise exception 'reservation_accept_not_authorized' using errcode = '42501';
    end if;
  end if;

  if v_new_st = 'converted' and v_old_st is distinct from 'converted' then
    select o.id into v_paid_order
    from public.orders o
    where o.live_item_id = NEW.live_item_id
      and o.buyer_id = NEW.buyer_id
      and lower(trim(coalesce(o.status, ''))) in (
        'pago', 'enviado', 'entregue', 'concluido'
      )
      and (
        coalesce(o.amount_paid_cents, 0) > 0
        or coalesce(nullif(trim(o.stripe_payment_intent_id), ''), '') <> ''
      )
    order by o.created_at desc
    limit 1;
    if v_paid_order is null then
      raise exception 'convert_requires_paid_order' using errcode = '42501';
    end if;
    NEW.processed_by_user_id := coalesce(NEW.processed_by_user_id, v_uid);
  end if;

  v_need_capacity := v_new_consumes
    and ((not v_old_consumes) or (NEW.requested_qty > coalesce(OLD.requested_qty, 0)));

  if v_need_capacity then
    if NEW.live_item_id is null then
      raise exception 'qty_exceeds_stock' using errcode = '23514';
    end if;
    perform pg_advisory_xact_lock(hashtext(NEW.live_item_id::text || ':live_res_cap'));
    v_avail := public.batata_live_reservation_accept_available(NEW.live_item_id, NEW.id);
    if NEW.requested_qty > v_avail then
      raise exception 'qty_exceeds_stock' using errcode = '23514';
    end if;
  end if;

  NEW.seller_id := coalesce(v_live_owner, OLD.seller_id);
  return NEW;
end;
$function$;

comment on function public.batata_live_reservation_guard_authority() is
  'LRR authority guard; commerce_engine may insert guaranteed+accepted (ZIP 198 P0-0221).';
