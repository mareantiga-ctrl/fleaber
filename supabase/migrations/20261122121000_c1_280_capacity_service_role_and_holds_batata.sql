-- Mission 280 / A2-F01 + A2-F03
-- F01: capacity guards must run on service_role settle (Stripe webhook/CPI).
-- F03: release checkout holds past TTL even when attempt is queued for Stripe reconcile.
-- BATATA: do not weaken JWT money freezes; capacity ≠ finance column freeze.

begin;

-- ---------------------------------------------------------------------------
-- A2-F01 — product / live_item capacity for ALL writers including service_role
-- ---------------------------------------------------------------------------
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
  -- Classified heal only — never blanket service_role bypass.
  begin
    v_bypass := current_setting('batata.allow_capacity_bypass', true);
  exception when others then
    v_bypass := '';
  end;
  if coalesce(v_bypass, '') = '1' then
    return NEW;
  end if;

  if NEW.live_item_id is not null then
    -- Serialize concurrent settles on the same live_item.
    perform pg_advisory_xact_lock(
      ('x' || substr(md5(NEW.live_item_id::text), 1, 16))::bit(64)::bigint
    );

    select
      lower(trim(coalesce(li.status, ''))),
      greatest(coalesce(li.quantity, 1), 1)
    into v_li_status, v_li_qty
    from public.live_items li where li.id = NEW.live_item_id;

    -- Optional stock snap (may be missing for inactive rows) — never raise capacity.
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

    -- live_item unique capacity must count pago/fulfilled — holds_product_qty
    -- intentionally excludes pago (stock already decremented), so peer pago
    -- rows were invisible and service_role could double-settle (A2-F01).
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
        -- Allow same-status no-op updates that do not increase demand.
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
  '280: capacity for JWT + service_role settle; advisory lock per live_item; GUC batata.allow_capacity_bypass=1 heal only.';

-- LRR capacity: remove service_role / allow_internal bypass (settle sets that GUC).
create or replace function public.batata_orders_guard_lrr_capacity()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_cap int := 0;
  v_used int := 0;
  v_need int := 0;
  v_st text;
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

  -- commerce_engine may insert under begin/convert — still enforce LRR ceiling.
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
      'cancelado', 'cancelled', 'rejected', 'expired', 'cancelado_reembolsado'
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
$function$;

comment on function public.batata_orders_guard_lrr_capacity() is
  '280: LRR capacity applies to service_role settle; no allow_internal bypass.';

-- ---------------------------------------------------------------------------
-- A2-F03 — GC holds past expires_at + release on Stripe queue branch
-- ---------------------------------------------------------------------------
create or replace function public.batata_expire_checkout_holds_past_ttl(
  p_limit integer default 200
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_role text := coalesce(auth.role(), '');
  v_n int := 0;
  v_lim int := greatest(1, least(coalesce(p_limit, 200), 1000));
begin
  if v_role is distinct from 'service_role'
     and current_user is distinct from 'postgres' then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  with doomed as (
    select h.id
    from public.commerce_checkout_holds h
    where h.status = 'active'
      and h.expires_at is not null
      and h.expires_at < timezone('utc', now())
    order by h.expires_at asc
    limit v_lim
    for update skip locked
  )
  update public.commerce_checkout_holds h
  set status = 'released',
      released_at = coalesce(h.released_at, timezone('utc', now()))
  from doomed d
  where h.id = d.id;
  get diagnostics v_n = row_count;

  return jsonb_build_object('ok', true, 'released', v_n);
end;
$function$;

revoke all on function public.batata_expire_checkout_holds_past_ttl(integer)
  from public, anon, authenticated;
grant execute on function public.batata_expire_checkout_holds_past_ttl(integer)
  to service_role;

create or replace function public.batata_expire_stale_commerce_checkouts(
  p_limit integer default 100
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_role text := coalesce(auth.role(), '');
  r record;
  v_n int := 0;
  v_queued int := 0;
  v_direct int := 0;
  v_h int;
  v_o int;
  v_lim int := greatest(1, least(coalesce(p_limit, 100), 500));
  v_has_stripe boolean;
  v_gc jsonb;
  v_gc_pago jsonb;
  v_holds_gc jsonb;
begin
  if v_role is distinct from 'service_role'
     and current_user is distinct from 'postgres' then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  -- Always sweep holds past TTL first (independent of Stripe queue lag).
  v_holds_gc := public.batata_expire_checkout_holds_past_ttl(greatest(v_lim, 200));

  for r in
    select a.id, a.status, a.stripe_checkout_session_id, a.stripe_payment_intent_id
    from public.commerce_checkout_attempts a
    where a.expires_at is not null
      and a.expires_at < timezone('utc', now())
      and lower(trim(coalesce(a.status, ''))) in (
        'drafted', 'payment_started_valid', 'payment_processing', 'awaiting_payment'
      )
    order by a.expires_at asc
    limit v_lim
    for update skip locked
  loop
    v_has_stripe :=
      nullif(trim(coalesce(r.stripe_checkout_session_id, '')), '') is not null
      or nullif(trim(coalesce(r.stripe_payment_intent_id, '')), '') is not null
      or exists (
        select 1 from public.orders o
        where o.checkout_attempt_id = r.id
          and (
            trim(coalesce(o.stripe_checkout_session_id, '')) like 'cs_%'
            or trim(coalesce(o.stripe_payment_intent_id, '')) like 'pi_%'
          )
      );

    if v_has_stripe then
      if nullif(trim(coalesce(r.stripe_checkout_session_id, '')), '') is null then
        update public.commerce_checkout_attempts a
        set stripe_checkout_session_id = s.sid,
            updated_at = timezone('utc', now())
        from (
          select trim(o.stripe_checkout_session_id) as sid
          from public.orders o
          where o.checkout_attempt_id = r.id
            and trim(coalesce(o.stripe_checkout_session_id, '')) like 'cs_%'
          order by o.created_at desc nulls last
          limit 1
        ) s
        where a.id = r.id
          and s.sid is not null;
      end if;

      if nullif(trim(coalesce(r.stripe_payment_intent_id, '')), '') is null then
        update public.commerce_checkout_attempts a
        set stripe_payment_intent_id = s.pid,
            updated_at = timezone('utc', now())
        from (
          select trim(o.stripe_payment_intent_id) as pid
          from public.orders o
          where o.checkout_attempt_id = r.id
            and trim(coalesce(o.stripe_payment_intent_id, '')) like 'pi_%'
          order by o.created_at desc nulls last
          limit 1
        ) s
        where a.id = r.id
          and s.pid is not null
          and nullif(trim(coalesce(a.stripe_payment_intent_id, '')), '') is null;
      end if;

      -- 280: release holds past TTL even when waiting for Stripe reconcile.
      update public.commerce_checkout_holds
      set status = 'released',
          released_at = coalesce(released_at, timezone('utc', now()))
      where attempt_id = r.id
        and status = 'active'
        and expires_at is not null
        and expires_at < timezone('utc', now());

      insert into public.commerce_checkout_expire_queue (attempt_id, reason, next_retry_at)
      values (r.id, 'needs_stripe_terminal_reconcile', timezone('utc', now()))
      on conflict (attempt_id) do update
        set next_retry_at = case
          when commerce_checkout_expire_queue.processed_at is null
            then least(
              coalesce(commerce_checkout_expire_queue.next_retry_at, timezone('utc', now())),
              timezone('utc', now())
            )
          else commerce_checkout_expire_queue.next_retry_at
        end
      where commerce_checkout_expire_queue.processed_at is null;
      v_queued := v_queued + 1;
      v_n := v_n + 1;
      continue;
    end if;

    update public.commerce_checkout_holds
    set status = 'released', released_at = timezone('utc', now())
    where attempt_id = r.id and status = 'active';
    get diagnostics v_h = row_count;

    update public.commerce_checkout_attempts
    set status = 'timed_out', updated_at = timezone('utc', now())
    where id = r.id and status is distinct from 'payment_succeeded';

    perform set_config('batata.allow_internal_order_cols', '1', true);
    update public.orders o
    set status = 'cancelado', expiry_reason = 'payment_processing'
    where o.checkout_attempt_id = r.id
      and lower(trim(coalesce(o.status, ''))) in (
        'reserva_pendente', 'pendente', 'aguarda_pagamento',
        'aguarda_confirmacao', 'reservado'
      );
    get diagnostics v_o = row_count;

    v_direct := v_direct + 1;
    v_n := v_n + 1;
  end loop;

  v_gc := public.batata_expire_queue_gc_terminal_no_stripe(greatest(v_lim, 200));
  v_gc_pago := public.batata_expire_queue_gc_order_already_pago(greatest(v_lim, 50));

  return jsonb_build_object(
    'ok', true,
    'scanned', v_n,
    'queued_for_stripe_reconcile', v_queued,
    'expired_direct_no_stripe', v_direct,
    'holds_past_ttl_released', coalesce((v_holds_gc->>'released')::int, 0),
    'gc_terminal_no_stripe', coalesce((v_gc->>'gc_terminal_no_stripe')::int, 0),
    'gc_order_already_pago', coalesce((v_gc_pago->>'reconciled_order_already_pago')::int, 0)
  );
end;
$function$;

revoke all on function public.batata_expire_stale_commerce_checkouts(integer)
  from public, anon, authenticated;
grant execute on function public.batata_expire_stale_commerce_checkouts(integer)
  to service_role;

commit;
