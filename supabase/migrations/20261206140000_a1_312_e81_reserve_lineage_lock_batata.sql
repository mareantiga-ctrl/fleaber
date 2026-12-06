-- DE-312-16 / RT-A1-299-RESERVE-LAST-UNIT — lineage advisory lock (NO soft-hold)
-- Context: F-A1-299-001 dual PENDING on qty=1 is allowed under Decisões 6–8 / 300.1
-- (pending does NOT block stock). Soft-hold 300 must NOT return.
-- Residual race after #42 stock bridge: accept/GUARANTEED/checkout can oversell when
-- sibling live_items share logical_item (or product) but lock keys differ
-- (coalesce(product_id, live_item_id) vs engine lineage pool).
-- Fix: serialize reserve/accept/order-capacity on batata_commerce_lineage_lock_key.
-- Does NOT change pending cross-block policy.

CREATE OR REPLACE FUNCTION public.batata_commerce_lineage_lock_key(p_live_item_id uuid)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
  SELECT coalesce(
           (
             SELECT coalesce(
                      li.logical_item_id::text,
                      coalesce(li.product_id, li.checkout_product_id)::text,
                      li.id::text
                    )
             FROM public.live_items li
             WHERE li.id = p_live_item_id
           ),
           p_live_item_id::text
         ) || ':commerce_reserve';
$function$;

COMMENT ON FUNCTION public.batata_commerce_lineage_lock_key(uuid) IS
  'DE-312-16 advisory lock key: logical_item → product → live_item. Pending soft-hold NOT revived.';

REVOKE ALL ON FUNCTION public.batata_commerce_lineage_lock_key(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.batata_commerce_lineage_lock_key(uuid)
  TO authenticated, service_role;


CREATE OR REPLACE FUNCTION public.batata_reserve_with_policy(p_seller_id uuid, p_buyer_id uuid, p_live_id uuid, p_live_item_id uuid, p_qty integer DEFAULT 1, p_source text DEFAULT 'fleaber_live'::text, p_guest_session_id uuid DEFAULT NULL::uuid, p_identity_linked boolean DEFAULT true, p_notes text DEFAULT NULL::text, p_actor_mode text DEFAULT 'buyer'::text, p_idempotency_key text DEFAULT NULL::text)
 RETURNS jsonb
 language plpgsql
 security definer
 set search_path to 'public'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_qty integer := greatest(coalesce(p_qty, 1), 1);
  v_lock_key text;
  v_avail integer;
  v_decision jsonb;
  v_outcome text;
  v_request_kind text;
  v_status text;
  v_ttl integer;
  v_expires timestamptz;
  v_row public.live_reservation_requests%rowtype;
  v_li public.live_items%rowtype;
  v_live public.lives%rowtype;
  v_canonical_live_id uuid;
  v_seller uuid;
  v_product uuid;
  v_prod_seller uuid;
  v_event jsonb;
  v_mode text := lower(trim(coalesce(p_actor_mode, 'buyer')));
  v_idem text := nullif(trim(coalesce(p_idempotency_key, '')), '');
begin
  perform set_config('batata.allow_internal_live_ops', '1', true);
  if p_live_item_id is null or p_seller_id is null then
    return jsonb_build_object('ok', false, 'error', 'missing_args');
  end if;

  if v_idem is not null and (v_idem like 'fb_cmt:%' or v_idem like 'ps_face:%') then
    return jsonb_build_object('ok', false, 'error', 'invalid_idempotency_key');
  end if;

  select * into v_li from public.live_items where id = p_live_item_id;
  if v_li.id is null then
    return jsonb_build_object('ok', false, 'error', 'live_item_not_found');
  end if;

  v_canonical_live_id := v_li.live_id;
  if v_canonical_live_id is null then
    return jsonb_build_object('ok', false, 'error', 'live_item_no_live');
  end if;

  if p_live_id is not null and p_live_id is distinct from v_canonical_live_id then
    return jsonb_build_object('ok', false, 'error', 'live_item_live_mismatch');
  end if;

  select * into v_live from public.lives where id = v_canonical_live_id;
  if v_live.id is null then
    return jsonb_build_object('ok', false, 'error', 'live_not_found');
  end if;

  v_seller := coalesce(v_live.seller_id, v_live.vendedor_id);
  if v_seller is null then
    return jsonb_build_object('ok', false, 'error', 'live_seller_missing');
  end if;

  if p_seller_id is distinct from v_seller then
    return jsonb_build_object('ok', false, 'error', 'seller_mismatch');
  end if;

  if exists (
    select 1 from public.profiles p
    where p.id = v_seller and coalesce(p.vacation_mode, false) = true
  ) then
    if v_role is distinct from 'service_role' and v_mode is distinct from 'seller_for_buyer' then
      return jsonb_build_object(
        'ok', false,
        'error', 'seller_on_vacation',
        'outcome', 'UNAVAILABLE',
        'vacation_mode', true
      );
    end if;
  end if;

  if v_role is distinct from 'service_role' then
    if v_uid is null then
      return jsonb_build_object('ok', false, 'error', 'not_authenticated');
    end if;
    if v_mode = 'seller_for_buyer' then
      if v_uid is distinct from v_seller
         and not public.batata_staff_has_permission(v_seller, 'can_manage_reservations') then
        return jsonb_build_object('ok', false, 'error', 'not_allowed');
      end if;
      if p_buyer_id is null then
        return jsonb_build_object('ok', false, 'error', 'missing_buyer');
      end if;
    else
      if p_buyer_id is null or p_buyer_id is distinct from v_uid then
        return jsonb_build_object('ok', false, 'error', 'buyer_self_only');
      end if;
    end if;
  end if;

  v_product := coalesce(v_li.product_id, v_li.checkout_product_id);
  if v_product is not null then
    select pr.seller_id into v_prod_seller
    from public.products pr
    where pr.id = v_product;
    if v_prod_seller is not null and v_prod_seller is distinct from v_seller then
      return jsonb_build_object('ok', false, 'error', 'product_seller_mismatch');
    end if;
  end if;

  -- DE-312-16: serialize on logical_item lineage (same stock pool as engine), not product-only.
  v_lock_key := public.batata_commerce_lineage_lock_key(p_live_item_id);
  perform pg_advisory_xact_lock(hashtext(v_lock_key));

  if v_idem is not null and p_buyer_id is not null then
    select * into v_row
    from public.live_reservation_requests
    where idempotency_key = v_idem
      and buyer_id = p_buyer_id
    order by created_at desc
    limit 1;
    if v_row.id is not null then
      return jsonb_build_object(
        'ok', true,
        'duplicate', true,
        'request_id', v_row.id,
        'status', v_row.status,
        'request_kind', v_row.request_kind,
        'outcome', coalesce(v_row.status, 'PENDING_APPROVAL')
      );
    end if;
  end if;

  -- F-A1-2932-001: fresh keys must not open a second PENDING on the same item.
  if p_buyer_id is not null then
    select * into v_row
    from public.live_reservation_requests
    where buyer_id = p_buyer_id
      and live_item_id = p_live_item_id
      and status = 'pending'
      and (expires_at is null or expires_at > timezone('utc', now()))
    order by created_at desc
    limit 1;
    if v_row.id is not null then
      if v_qty is distinct from v_row.requested_qty then
        update public.live_reservation_requests
        set
          requested_qty = v_qty,
          idempotency_key = coalesce(v_idem, idempotency_key),
          notes = coalesce(p_notes, notes),
          updated_at = timezone('utc', now())
        where id = v_row.id
        returning * into v_row;
      elsif v_idem is not null and v_row.idempotency_key is distinct from v_idem then
        update public.live_reservation_requests
        set
          idempotency_key = coalesce(idempotency_key, v_idem),
          updated_at = timezone('utc', now())
        where id = v_row.id
        returning * into v_row;
      end if;
      return jsonb_build_object(
        'ok', true,
        'duplicate', true,
        'request_id', v_row.id,
        'status', v_row.status,
        'request_kind', v_row.request_kind,
        'outcome', 'PENDING_APPROVAL',
        'reason', 'open_pending_reuse'
      );
    end if;
  end if;

  v_avail := public.batata_live_item_available_qty_engine(p_live_item_id);

  v_decision := public.batata_commerce_decide_reservation_outcome(
    v_seller,
    p_buyer_id,
    v_avail,
    v_qty,
    coalesce(p_identity_linked, true)
  );

  if coalesce((v_decision->>'ok')::boolean, false) = false then
    return v_decision;
  end if;

  v_outcome := v_decision->>'outcome';
  if v_outcome = 'UNAVAILABLE' then
    return jsonb_build_object(
      'ok', true,
      'outcome', 'UNAVAILABLE',
      'decision', v_decision,
      'request_id', null
    );
  end if;

  v_avail := public.batata_live_item_available_qty_engine(p_live_item_id);
  if v_avail < v_qty then
    return jsonb_build_object(
      'ok', true,
      'outcome', 'UNAVAILABLE',
      'decision', v_decision,
      'request_id', null,
      'reason', 'stock_race'
    );
  end if;

  v_request_kind := v_decision->>'request_kind';
  v_status := v_decision->>'status';
  v_ttl := nullif(v_decision->>'ttl_seconds', '')::integer;

  if v_outcome = 'GUARANTEED' then
    v_expires := timezone('utc', now()) + make_interval(secs => v_ttl);
  elsif v_outcome = 'PENDING_APPROVAL' then
    v_expires := timezone('utc', now()) + interval '45 minutes';
  else
    v_expires := null;
  end if;

  perform set_config('batata.commerce_engine', '1', true);

  begin
    insert into public.live_reservation_requests (
      live_id,
      live_item_id,
      seller_id,
      buyer_id,
      requested_qty,
      status,
      source,
      notes,
      expires_at,
      request_kind,
      policy_mode_snapshot,
      untrusted_mode_snapshot,
      trust_decision_snapshot,
      ttl_seconds_snapshot,
      policy_version_snapshot,
      guest_session_id,
      idempotency_key
    ) values (
      v_canonical_live_id,
      p_live_item_id,
      v_seller,
      p_buyer_id,
      v_qty,
      v_status,
      coalesce(nullif(trim(p_source), ''), 'fleaber_live'),
      p_notes,
      v_expires,
      v_request_kind,
      v_decision->>'policy_mode',
      v_decision->>'untrusted_mode',
      v_decision->'trust'->>'decision',
      v_ttl,
      nullif(v_decision->>'policy_version', '')::integer,
      p_guest_session_id,
      v_idem
    )
    returning * into v_row;
  exception when unique_violation then
    -- Concurrent double-insert race on open pending unique index.
    select * into v_row
    from public.live_reservation_requests
    where buyer_id = p_buyer_id
      and live_item_id = p_live_item_id
      and status = 'pending'
    order by created_at desc
    limit 1;
    if v_row.id is null then
      raise;
    end if;
    return jsonb_build_object(
      'ok', true,
      'duplicate', true,
      'request_id', v_row.id,
      'status', v_row.status,
      'request_kind', v_row.request_kind,
      'outcome', 'PENDING_APPROVAL',
      'reason', 'open_pending_unique_race'
    );
  end;

  if v_outcome = 'GUARANTEED' then
    begin
      perform public.batata_recompute_live_item_status(p_live_item_id);
    exception when others then
      null;
    end;
    v_event := public.batata_commerce_emit_reservation_event(
      v_row.id,
      'reservation_guaranteed',
      jsonb_build_object(
        'expires_at', v_row.expires_at,
        'ttl_seconds', v_ttl,
        'source', 'reserve_with_policy',
        'live_item_id', p_live_item_id,
        'buyer_id', p_buyer_id,
        'seller_id', v_seller
      )
    );
    perform public.batata_close_pending_for_stock(p_live_item_id, v_row.id);
  end if;

  return jsonb_build_object(
    'ok', true,
    'duplicate', false,
    'outcome', v_outcome,
    'request_id', v_row.id,
    'status', v_row.status,
    'request_kind', v_row.request_kind,
    'expires_at', v_row.expires_at,
    'ttl_seconds_snapshot', v_row.ttl_seconds_snapshot,
    'policy_version_snapshot', v_row.policy_version_snapshot,
    'trust_decision_snapshot', v_row.trust_decision_snapshot,
    'decision', v_decision,
    'd19_event', coalesce(v_event, '{}'::jsonb),
    'available_qty_after', public.batata_live_item_available_qty_engine(p_live_item_id)
  );
end;
$function$;

create or replace function public.batata_commerce_accept_pending(
  p_request_id uuid,
  p_processed_by uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_actor uuid;
  v_req public.live_reservation_requests%rowtype;
  v_settings public.seller_reservation_settings%rowtype;
  v_trust jsonb;
  v_has_benefit boolean;
  v_ttl integer;
  v_avail integer;
  v_lock_key text;
  v_product uuid;
  v_li public.live_items%rowtype;
  v_event jsonb;
begin
  if p_request_id is null then
    return jsonb_build_object('ok', false, 'error', 'missing_request_id');
  end if;

  -- Actor resolution MUST use JWT role, never current_user (DEFINER owner = postgres).
  if v_role = 'authenticated' then
    v_actor := v_uid; -- ignore p_processed_by entirely
  elsif v_role = 'service_role' then
    v_actor := coalesce(p_processed_by, v_uid);
  else
    -- Direct SQL / jobs without JWT claim
    v_actor := coalesce(p_processed_by, v_uid);
  end if;

  select * into v_req
  from public.live_reservation_requests
  where id = p_request_id
  for update;

  if v_req.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;

  -- Authz: service_role bypass; authenticated must be seller or staff
  if v_role is distinct from 'service_role' then
    if v_uid is null then
      return jsonb_build_object('ok', false, 'error', 'not_authenticated');
    end if;
    if v_uid is distinct from v_req.seller_id then
      if not public.batata_staff_has_permission(v_req.seller_id, 'can_manage_reservations') then
        return jsonb_build_object('ok', false, 'error', 'seller_only');
      end if;
    end if;
  end if;

  if v_req.status is distinct from 'pending'
     or coalesce(v_req.request_kind, 'approval_pending') is distinct from 'approval_pending' then
    return jsonb_build_object(
      'ok', false,
      'error', 'not_approval_pending',
      'status', v_req.status,
      'request_kind', v_req.request_kind
    );
  end if;

  select * into v_li from public.live_items where id = v_req.live_item_id;
  v_product := coalesce(v_li.product_id, v_li.checkout_product_id);
  -- DE-312-16: lineage lock aligns accept serialization with stock engine pool.
  v_lock_key := public.batata_commerce_lineage_lock_key(v_req.live_item_id);
  perform pg_advisory_xact_lock(hashtext(v_lock_key));

  v_avail := public.batata_live_item_available_qty_engine(v_req.live_item_id);
  if v_avail < greatest(coalesce(v_req.requested_qty, 1), 1) then
    update public.live_reservation_requests
    set
      status = 'expired',
      expiry_reason = 'stock_unavailable',
      unavailable_at = timezone('utc', now()),
      notes = trim(both ' |' from coalesce(notes, '') || ' | accept_no_stock'),
      processed_by_user_id = v_actor,
      updated_at = timezone('utc', now())
    where id = v_req.id;

    perform public.batata_commerce_emit_reservation_event(
      v_req.id,
      'pending_stock_unavailable',
      jsonb_build_object('source', 'accept_no_stock', 'available_qty', v_avail)
    );

    return jsonb_build_object(
      'ok', true,
      'outcome', 'UNAVAILABLE',
      'request_id', v_req.id,
      'status', 'expired',
      'expiry_reason', 'stock_unavailable',
      'available_qty', v_avail,
      'processed_by_user_id', v_actor
    );
  end if;

  select * into v_settings
  from public.seller_reservation_settings
  where seller_id = v_req.seller_id;

  v_trust := public.batata_buyer_trust_decision(v_req.seller_id, v_req.buyer_id);
  v_has_benefit := coalesce((v_trust->>'has_benefit')::boolean, false);

  if v_settings.seller_id is not null then
    v_ttl := case
      when v_has_benefit then v_settings.trusted_ttl_seconds
      else v_settings.normal_ttl_seconds
    end;
  else
    v_ttl := 432000;
  end if;

  update public.live_reservation_requests
  set
    status = 'accepted',
    request_kind = 'guaranteed',
    expires_at = timezone('utc', now()) + make_interval(secs => v_ttl),
    ttl_seconds_snapshot = v_ttl,
    policy_mode_snapshot = coalesce(v_settings.policy_mode, policy_mode_snapshot),
    untrusted_mode_snapshot = coalesce(v_settings.untrusted_mode, untrusted_mode_snapshot),
    trust_decision_snapshot = coalesce(v_trust->>'decision', trust_decision_snapshot),
    policy_version_snapshot = coalesce(v_settings.policy_version, policy_version_snapshot),
    processed_by_user_id = v_actor,
    updated_at = timezone('utc', now())
  where id = v_req.id
  returning * into v_req;

  begin
    perform public.batata_recompute_live_item_status(v_req.live_item_id);
  exception when others then
    null;
  end;

  v_event := public.batata_commerce_emit_reservation_event(
    v_req.id,
    'reservation_guaranteed',
    jsonb_build_object(
      'expires_at', v_req.expires_at,
      'ttl_seconds', v_ttl,
      'source', 'seller_accept',
      'live_item_id', v_req.live_item_id,
      'processed_by_user_id', v_actor
    )
  );

  perform public.batata_close_pending_for_stock(v_req.live_item_id, v_req.id);

  return jsonb_build_object(
    'ok', true,
    'outcome', 'GUARANTEED',
    'request_id', v_req.id,
    'status', v_req.status,
    'request_kind', v_req.request_kind,
    'expires_at', v_req.expires_at,
    'ttl_seconds_snapshot', v_req.ttl_seconds_snapshot,
    'processed_by_user_id', v_req.processed_by_user_id,
    'd19_event', v_event,
    'available_qty_after', public.batata_live_item_available_qty_engine(v_req.live_item_id)
  );
end;
$$;

COMMENT ON FUNCTION public.batata_commerce_accept_pending(uuid, uuid) IS
  'Seller/staff accept. Authenticated actor ALWAYS auth.uid(); p_processed_by ignored. service_role may set actor. Uses auth.role() not current_user (DEFINER-safe). DE-312-16 lineage advisory lock.';

REVOKE ALL ON FUNCTION public.batata_commerce_accept_pending(uuid, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.batata_commerce_accept_pending(uuid, uuid)
  TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.batata_reserve_with_policy(
  uuid, uuid, uuid, uuid, integer, text, uuid, boolean, text, text, text
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.batata_reserve_with_policy(
  uuid, uuid, uuid, uuid, integer, text, uuid, boolean, text, text, text
) TO authenticated, service_role;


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
    -- DE-312-16: lock lineage pool (not bare live_item) so sibling items serialize.
    perform pg_advisory_xact_lock(
      hashtext(public.batata_commerce_lineage_lock_key(NEW.live_item_id))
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

NOTIFY pgrst, 'reload schema';
