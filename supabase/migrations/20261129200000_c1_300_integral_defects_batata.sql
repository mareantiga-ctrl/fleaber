-- C1-300 — integral defects from audit 299 (BATATA)
-- F-A2-299-002 hand enviado (orders.updated_at missing)
-- F-A2-299-003 cancel chat bigint vs uuid
-- F-A2-299-001 guest bag claim buyer_id null
-- F-A4-299-012 offer underpay REST
-- F-A1-299-001 last-unit dual PENDING cross-buyer
-- F-A4-299-003 draft+listed hygiene

-- ---------------------------------------------------------------------------
-- F-A2-299-002 — hand «Marcar enviado» must not touch missing updated_at
-- ---------------------------------------------------------------------------
create or replace function public.batata_seller_mark_hand_enviado(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_ord public.orders%rowtype;
  v_ship text;
begin
  if p_order_id is null then
    return jsonb_build_object('ok', false, 'error', 'missing_order');
  end if;

  select * into v_ord from public.orders where id = p_order_id for update;
  if v_ord.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;

  if v_role is distinct from 'service_role' then
    if v_uid is null then
      return jsonb_build_object('ok', false, 'error', 'not_authenticated');
    end if;
    if v_uid is distinct from v_ord.seller_id then
      return jsonb_build_object('ok', false, 'error', 'seller_only');
    end if;
  end if;

  v_ship := lower(trim(coalesce(v_ord.shipping_method, '')));
  if v_ship not like '%hand%'
     and v_ship not like '%mao%'
     and v_ship not like '%mão%'
     and v_ship not like '%pickup%' then
    return jsonb_build_object(
      'ok', false,
      'error', 'not_hand_delivery',
      'shipping_method', v_ord.shipping_method
    );
  end if;

  if lower(trim(coalesce(v_ord.status, ''))) not in (
    'pago', 'paid', 'aguarda_envio', 'em_preparacao', 'preparacao'
  ) then
    return jsonb_build_object(
      'ok', false,
      'error', 'invalid_status',
      'status', v_ord.status
    );
  end if;

  begin
    perform set_config('batata.allow_order_status_transition', '1', true);
  exception when others then null;
  end;

  -- orders has no updated_at column in production — only status transition.
  update public.orders
  set status = 'enviado'
  where id = v_ord.id
  returning * into v_ord;

  return jsonb_build_object(
    'ok', true,
    'order_id', v_ord.id,
    'status', v_ord.status
  );
end;
$$;

revoke all on function public.batata_seller_mark_hand_enviado(uuid) from public, anon;
grant execute on function public.batata_seller_mark_hand_enviado(uuid)
  to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- F-A2-299-003 — cancel unpaid → chat message (chats.id is uuid)
-- ---------------------------------------------------------------------------
create or replace function public.batata_orders_post_cancel_chat()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_chat_id uuid;
  v_old text := lower(trim(coalesce(old.status, '')));
  v_new text := lower(trim(coalesce(new.status, '')));
  v_text text;
  v_seller uuid := new.seller_id;
begin
  if v_old = v_new then
    return new;
  end if;
  if v_new not in ('cancelado', 'cancelled', 'canceled', 'cancelada') then
    return new;
  end if;
  if coalesce(new.amount_paid_cents, 0) > 0 then
    return new;
  end if;
  if new.buyer_id is null or v_seller is null then
    return new;
  end if;

  select c.id into v_chat_id
  from public.chats c
  where c.product_id is not distinct from new.product_id
    and (
      (c.user_a = new.buyer_id and c.user_b = v_seller)
      or (c.user_b = new.buyer_id and c.user_a = v_seller)
    )
  order by c.last_message_time desc nulls last, c.created_at desc
  limit 1;

  if v_chat_id is null then
    return new;
  end if;

  v_text := 'Fleaber · sistema — Pedido cancelado. [[fleaber_order_cancel:' || new.id::text || ']]';

  if exists (
    select 1 from public.chat_messages m
    where m.chat_id = v_chat_id
      and m.text like '%fleaber_order_cancel:' || new.id::text || '%'
  ) then
    return new;
  end if;

  insert into public.chat_messages (chat_id, sender_id, receiver_id, text, is_reservation)
  values (
    v_chat_id,
    v_seller,
    new.buyer_id,
    v_text,
    false
  );
  return new;
exception when others then
  return new;
end;
$$;

drop trigger if exists trg_batata_orders_post_cancel_chat on public.orders;
create trigger trg_batata_orders_post_cancel_chat
  after update of status on public.orders
  for each row execute function public.batata_orders_post_cancel_chat();

-- ---------------------------------------------------------------------------
-- F-A2-299-001 — guest checkout claim (buyer_id null + guest_session_id)
-- ---------------------------------------------------------------------------
create or replace function public.batata_bag_checkout_claim(
  p_order_ids uuid[],
  p_claim_token text
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_ids uuid[];
  r record;
  v_sid text;
  v_any_cs text := null;
  v_any_other_claim boolean := false;
  v_buyer_busy boolean := false;
  v_expired boolean;
  v_ms bigint;
  v_now_ms bigint := (extract(epoch from clock_timestamp()) * 1000)::bigint;
  v_ttl_ms bigint := 120000;
  v_skew_ms bigint := 60000;
  v_updated int := 0;
  v_buyer uuid;
  v_guest uuid;
  v_lock_key text;
  v_mutex_token text;
  v_mutex_exp timestamptz;
begin
  if p_order_ids is null or cardinality(p_order_ids) < 1
     or length(trim(coalesce(p_claim_token, ''))) < 12 then
    return jsonb_build_object('ok', false, 'error', 'invalid_args');
  end if;

  select array_agg(x order by x) into v_ids
  from (select distinct unnest(p_order_ids) as x) s
  where x is not null;

  if v_ids is null or cardinality(v_ids) < 1 then
    return jsonb_build_object('ok', false, 'error', 'invalid_args');
  end if;

  select buyer_id, guest_session_id
    into v_buyer, v_guest
  from public.orders
  where id = v_ids[1];

  if v_buyer is null and v_guest is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_args');
  end if;

  -- Guest path: lock by guest_session_id; no buyer mutex row.
  if v_buyer is null then
    v_lock_key := 'batata_bag_claim_guest:' || v_guest::text;
    perform pg_advisory_xact_lock(
      ('x' || substr(md5(v_lock_key), 1, 16))::bit(64)::bigint
    );

    -- All claimed orders must share the same guest_session_id.
    if exists (
      select 1 from public.orders o
      where o.id = any (v_ids)
        and o.guest_session_id is distinct from v_guest
    ) then
      return jsonb_build_object('ok', false, 'error', 'guest_session_mismatch');
    end if;

    for r in
      select trim(o.stripe_checkout_session_id) as sid
      from public.orders o
      where o.guest_session_id = v_guest
        and o.status in (
          'reserva_pendente', 'reservado',
          'aguarda_confirmacao', 'aguarda_pagamento', 'premio_rifa'
        )
        and o.stripe_checkout_session_id like 'cs_%'
      order by
        case when o.id = any (v_ids) then 0 else 1 end,
        o.id
    loop
      v_any_cs := r.sid;
      exit;
    end loop;

    if v_any_cs is not null then
      return jsonb_build_object(
        'ok', true, 'action', 'reuse', 'session_id', v_any_cs
      );
    end if;

    for r in
      select id, stripe_checkout_session_id
      from public.orders
      where id = any(v_ids)
      order by id
      for update
    loop
      v_sid := nullif(trim(coalesce(r.stripe_checkout_session_id, '')), '');
      if v_sid is not null and v_sid like 'cs_%' then
        v_any_cs := v_sid;
      elsif v_sid is not null and v_sid like 'claiming:%'
            and v_sid is distinct from trim(p_claim_token) then
        v_expired := false;
        if v_sid ~ '^claiming:[0-9]{10,13}:' then
          begin
            v_ms := substring(v_sid from '^claiming:([0-9]{10,13}):')::bigint;
            if v_ms > v_now_ms + v_skew_ms then
              v_expired := true;
            elsif v_now_ms - v_ms > v_ttl_ms then
              v_expired := true;
            else
              v_any_other_claim := true;
            end if;
          exception when others then
            v_expired := true;
          end;
        else
          v_expired := true;
        end if;
        if v_expired then
          perform set_config('batata.allow_internal_order_cols', '1', true);
          update public.orders
          set stripe_checkout_session_id = null
          where id = r.id
            and stripe_checkout_session_id = v_sid;
        end if;
      end if;
    end loop;

    if v_any_cs is not null then
      return jsonb_build_object(
        'ok', true, 'action', 'reuse', 'session_id', v_any_cs
      );
    end if;

    if v_any_other_claim then
      return jsonb_build_object(
        'ok', true, 'action', 'wait', 'session_id', null
      );
    end if;

    perform set_config('batata.allow_internal_order_cols', '1', true);
    update public.orders
    set stripe_checkout_session_id = trim(p_claim_token)
    where id = any(v_ids)
      and (
        stripe_checkout_session_id is null
        or nullif(trim(stripe_checkout_session_id), '') is null
        or stripe_checkout_session_id = trim(p_claim_token)
      );
    get diagnostics v_updated = row_count;

    if v_updated < cardinality(v_ids) then
      for r in
        select stripe_checkout_session_id as sid
        from public.orders
        where id = any(v_ids)
          and stripe_checkout_session_id is not null
          and stripe_checkout_session_id is distinct from trim(p_claim_token)
      loop
        if trim(r.sid) like 'cs_%' then
          return jsonb_build_object(
            'ok', true, 'action', 'reuse', 'session_id', trim(r.sid)
          );
        end if;
      end loop;
      return jsonb_build_object(
        'ok', true, 'action', 'wait', 'session_id', null
      );
    end if;

    return jsonb_build_object(
      'ok', true, 'action', 'create', 'session_id', null, 'guest', true
    );
  end if;

  -- Authenticated buyer path (unchanged semantics).
  perform pg_advisory_xact_lock(
    ('x' || substr(md5('batata_bag_claim:' || v_buyer::text), 1, 16))::bit(64)::bigint
  );

  delete from public.batata_checkout_mutex
  where buyer_id = v_buyer and expires_at < now();

  for r in
    select trim(o.stripe_checkout_session_id) as sid
    from public.orders o
    where o.buyer_id = v_buyer
      and o.status in (
        'reserva_pendente', 'reservado',
        'aguarda_confirmacao', 'aguarda_pagamento', 'premio_rifa'
      )
      and o.stripe_checkout_session_id like 'cs_%'
    order by
      case when o.id = any (v_ids) then 0 else 1 end,
      o.id
  loop
    v_any_cs := r.sid;
    exit;
  end loop;

  if v_any_cs is not null then
    delete from public.batata_checkout_mutex where buyer_id = v_buyer;
    return jsonb_build_object(
      'ok', true, 'action', 'reuse', 'session_id', v_any_cs
    );
  end if;

  select claim_token, expires_at into v_mutex_token, v_mutex_exp
  from public.batata_checkout_mutex
  where buyer_id = v_buyer
  for update;

  if v_mutex_token is not null
     and v_mutex_token is distinct from trim(p_claim_token)
     and v_mutex_exp > now() then
    return jsonb_build_object(
      'ok', true, 'action', 'wait', 'session_id', null
    );
  end if;

  for r in
    select id, stripe_checkout_session_id
    from public.orders
    where id = any(v_ids)
    order by id
    for update
  loop
    v_sid := nullif(trim(coalesce(r.stripe_checkout_session_id, '')), '');
    if v_sid is not null and v_sid like 'cs_%' then
      v_any_cs := v_sid;
    elsif v_sid is not null and v_sid like 'claiming:%'
          and v_sid is distinct from trim(p_claim_token) then
      v_expired := false;
      if v_sid ~ '^claiming:[0-9]{10,13}:' then
        begin
          v_ms := substring(v_sid from '^claiming:([0-9]{10,13}):')::bigint;
          if v_ms > v_now_ms + v_skew_ms then
            v_expired := true;
          elsif v_now_ms - v_ms > v_ttl_ms then
            v_expired := true;
          else
            v_any_other_claim := true;
          end if;
        exception when others then
          v_expired := true;
        end;
      else
        v_expired := true;
      end if;
      if v_expired then
        perform set_config('batata.allow_internal_order_cols', '1', true);
        update public.orders
        set stripe_checkout_session_id = null
        where id = r.id
          and stripe_checkout_session_id = v_sid;
      end if;
    end if;
  end loop;

  if v_any_cs is not null then
    delete from public.batata_checkout_mutex where buyer_id = v_buyer;
    return jsonb_build_object(
      'ok', true, 'action', 'reuse', 'session_id', v_any_cs
    );
  end if;

  if v_any_other_claim then
    return jsonb_build_object(
      'ok', true, 'action', 'wait', 'session_id', null
    );
  end if;

  select exists (
    select 1
    from public.orders o
    where o.buyer_id = v_buyer
      and o.status in (
        'reserva_pendente', 'reservado',
        'aguarda_confirmacao', 'aguarda_pagamento', 'premio_rifa'
      )
      and o.stripe_checkout_session_id like 'claiming:%'
      and o.stripe_checkout_session_id is distinct from trim(p_claim_token)
      and (
        o.stripe_checkout_session_id !~ '^claiming:[0-9]{10,13}:'
        or (
          (extract(epoch from clock_timestamp()) * 1000)::bigint
            - substring(o.stripe_checkout_session_id from '^claiming:([0-9]{10,13}):')::bigint
        ) <= 120000
      )
  ) into v_buyer_busy;

  if v_buyer_busy then
    return jsonb_build_object(
      'ok', true, 'action', 'wait', 'session_id', null
    );
  end if;

  perform set_config('batata.allow_internal_order_cols', '1', true);
  update public.orders
  set stripe_checkout_session_id = trim(p_claim_token)
  where id = any(v_ids)
    and (
      stripe_checkout_session_id is null
      or nullif(trim(stripe_checkout_session_id), '') is null
      or stripe_checkout_session_id = trim(p_claim_token)
    );
  get diagnostics v_updated = row_count;

  if v_updated < cardinality(v_ids) then
    for r in
      select stripe_checkout_session_id as sid
      from public.orders
      where id = any(v_ids)
        and stripe_checkout_session_id is not null
        and stripe_checkout_session_id is distinct from trim(p_claim_token)
    loop
      if trim(r.sid) like 'cs_%' then
        return jsonb_build_object(
          'ok', true, 'action', 'reuse', 'session_id', trim(r.sid)
        );
      end if;
    end loop;
    return jsonb_build_object(
      'ok', true, 'action', 'wait', 'session_id', null
    );
  end if;

  insert into public.batata_checkout_mutex (buyer_id, claim_token, order_ids, expires_at)
  values (v_buyer, trim(p_claim_token), v_ids, now() + interval '120 seconds')
  on conflict (buyer_id) do update
    set claim_token = excluded.claim_token,
        order_ids = excluded.order_ids,
        expires_at = excluded.expires_at
  where public.batata_checkout_mutex.claim_token = trim(p_claim_token)
     or public.batata_checkout_mutex.expires_at < now();

  if not exists (
    select 1 from public.batata_checkout_mutex
    where buyer_id = v_buyer
      and claim_token = trim(p_claim_token)
  ) then
    return jsonb_build_object(
      'ok', true, 'action', 'wait', 'session_id', null
    );
  end if;

  return jsonb_build_object(
    'ok', true, 'action', 'create', 'session_id', null
  );
end;
$function$;

revoke all on function public.batata_bag_checkout_claim(uuid[], text) from public, anon;
grant execute on function public.batata_bag_checkout_claim(uuid[], text)
  to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- F-A4-299-012 — reject underpay offers (min €1 and >= 40% of list)
-- Preserves accept/reject counterparty rules from prod guard.
-- ---------------------------------------------------------------------------
create or replace function public.batata_product_offers_guard_authority()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_seller uuid;
  v_price numeric;
  v_vac boolean;
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_min numeric;
begin
  if v_role in ('service_role', 'supabase_admin') and v_uid is null then
    return new;
  end if;

  if tg_op = 'INSERT' then
    select p.seller_id, p.price, coalesce(pr.vacation_mode, false)
      into v_seller, v_price, v_vac
    from public.products p
    left join public.profiles pr on pr.id = p.seller_id
    where p.id = new.product_id;

    if v_seller is null then
      raise exception 'offer_product_missing' using errcode = 'P0001';
    end if;

    new.seller_id := v_seller;
    new.status := 'pending';
    new.responded_at := null;
    if v_uid is not null then
      if new.offered_by is null or new.offered_by not in ('buyer', 'seller') then
        new.offered_by := 'buyer';
      end if;
      if new.offered_by = 'buyer' then
        new.buyer_id := v_uid;
      end if;
    end if;
    if new.list_price is null then
      new.list_price := v_price;
    end if;
    if new.buyer_id is not null and new.buyer_id = new.seller_id then
      raise exception 'offer_buyer_is_seller' using errcode = 'P0001';
    end if;
    if v_vac then
      raise exception 'seller_on_vacation' using errcode = 'P0001';
    end if;

    v_min := greatest(1.0, round(coalesce(v_price, new.list_price, 0) * 0.40, 2));
    if new.amount is null
       or new.amount < v_min
       or new.amount > coalesce(v_price, new.list_price, new.amount)
       or new.amount > 100000 then
      raise exception 'invalid_offer_amount' using errcode = 'P0001';
    end if;
    return new;
  end if;

  if tg_op = 'UPDATE' then
    if new.product_id is distinct from old.product_id
       or new.buyer_id is distinct from old.buyer_id
       or new.seller_id is distinct from old.seller_id
       or new.offered_by is distinct from old.offered_by then
      raise exception 'offer_fields_immutable' using errcode = '42501';
    end if;
    if new.amount is distinct from old.amount then
      raise exception 'offer_amount_immutable' using errcode = '42501';
    end if;
    if lower(coalesce(old.status, '')) in (
      'accepted', 'rejected', 'expired', 'cancelled', 'superseded'
    ) then
      if new.status is distinct from old.status
         or new.responded_at is distinct from old.responded_at
         or new.amount is distinct from old.amount then
        raise exception 'offer_terminal_frozen' using errcode = '42501';
      end if;
      return new;
    end if;
    if lower(coalesce(new.status, '')) = 'accepted'
       and lower(coalesce(old.status, '')) is distinct from 'accepted' then
      if coalesce(old.offered_by, 'buyer') = 'buyer' then
        if v_uid is null or v_uid is distinct from old.seller_id then
          raise exception 'offer_accept_not_authorized' using errcode = '42501';
        end if;
      else
        if v_uid is null or v_uid is distinct from old.buyer_id then
          raise exception 'offer_accept_not_authorized' using errcode = '42501';
        end if;
      end if;
      new.responded_at := coalesce(new.responded_at, timezone('utc', now()));
    end if;
  end if;
  return new;
end;
$function$;

-- Expire leftover underpay probe offer (QA residue).
update public.product_offers
set status = 'expired',
    responded_at = timezone('utc', now())
where id = 'ca3e0dae-3375-4ffe-b018-b4a822846665'
  and status = 'pending'
  and amount < 1;

-- ---------------------------------------------------------------------------
-- F-A4-299-003 — drafts must not stay list_on_marketplace=true
-- ---------------------------------------------------------------------------
do $$
begin
  begin
    perform set_config('batata.allow_product_owner_write', '1', true);
  exception when others then null;
  end;
  begin
    perform set_config('batata.allow_internal_product_cols', '1', true);
  exception when others then null;
  end;
  update public.products
  set list_on_marketplace = false
  where coalesce(is_draft, false) = true
    and coalesce(list_on_marketplace, false) = true;
exception when others then
  raise notice 'draft marketplace hygiene skip: %', sqlerrm;
end $$;

-- ---------------------------------------------------------------------------
-- F-A1-299-001 — soft-hold open PENDING against available qty (last unit)
-- Patch batata_reserve_with_policy via insert-time check helper.
-- ---------------------------------------------------------------------------
create or replace function public.batata_live_item_open_pending_qty(p_live_item_id uuid)
returns integer
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(sum(r.requested_qty), 0)::int
  from public.live_reservation_requests r
  where r.live_item_id = p_live_item_id
    and lower(trim(coalesce(r.status, ''))) = 'pending';
$$;

revoke all on function public.batata_live_item_open_pending_qty(uuid) from public, anon;
grant execute on function public.batata_live_item_open_pending_qty(uuid)
  to authenticated, service_role;


-- F-A1-299-001 reserve soft-hold
CREATE OR REPLACE FUNCTION public.batata_reserve_with_policy(p_seller_id uuid, p_buyer_id uuid, p_live_id uuid, p_live_item_id uuid, p_qty integer DEFAULT 1, p_source text DEFAULT 'fleaber_live'::text, p_guest_session_id uuid DEFAULT NULL::uuid, p_identity_linked boolean DEFAULT true, p_notes text DEFAULT NULL::text, p_actor_mode text DEFAULT 'buyer'::text, p_idempotency_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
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

  v_lock_key := coalesce(v_product::text, p_live_item_id::text) || ':commerce_reserve';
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

  -- C1-300 / F-A1-299-001: open PENDING soft-holds last units (cross-buyer).
  if coalesce(v_decision->>'outcome','') = 'PENDING_APPROVAL' then
    if public.batata_live_item_open_pending_qty(p_live_item_id) + v_qty > v_avail then
      return jsonb_build_object(
        'ok', true,
        'outcome', 'UNAVAILABLE',
        'decision', v_decision,
        'request_id', null,
        'reason', 'pending_soft_hold_exhausted'
      );
    end if;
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


notify pgrst, 'reload schema';
