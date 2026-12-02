-- C1 ZIP 204 — fecho pendentes C7-F-010/011/012/014/016 + C7-F-006 notes + C6-F-009
-- Preserva P0 203. PENDING nunca bloqueia stock (só accepted).

-- ---------------------------------------------------------------------------
-- C7-F-012: held_qty — exclusão estreita (mesmo LRR / live_item), não qualquer compra SKU
-- ---------------------------------------------------------------------------
create or replace function public.batata_product_held_qty(
  p_product_id uuid,
  p_exclude_order_id uuid default null,
  p_exclude_order_ids uuid[] default null
)
returns integer
language plpgsql
stable
security definer
set search_path = public
as $function$
declare
  v_held int := 0;
  v_live int := 0;
  v_raffle int := 0;
  v_tech int := 0;
  v_pending_ttl interval := interval '90 minutes';
begin
  if p_product_id is null then
    return 0;
  end if;

  select coalesce(sum(greatest(coalesce(o.quantity, 1), 1)), 0)::int
    into v_held
  from public.orders o
  where o.product_id = p_product_id
    and (p_exclude_order_id is null or o.id is distinct from p_exclude_order_id)
    and (
      p_exclude_order_ids is null
      or cardinality(p_exclude_order_ids) = 0
      or not (o.id = any (p_exclude_order_ids))
    )
    and coalesce(o.status, '') not in (
      'cancelado', 'cancelled', 'rejected', 'expired'
    )
    and (
      public.batata_order_status_holds_product_qty(o.status)
      or lower(trim(coalesce(o.status, ''))) = 'premio_rifa'
    )
    and (
      lower(trim(coalesce(o.status, ''))) in (
        'reservado', 'aguarda_confirmacao', 'aguarda_pagamento', 'premio_rifa'
      )
      or (
        lower(trim(coalesce(o.status, ''))) in ('reserva_pendente', 'pendente')
        and o.created_at > (timezone('utc', now()) - v_pending_ttl)
        and o.checkout_attempt_id is null
      )
    );

  select coalesce(sum(greatest(coalesce(r.requested_qty, 1), 1)), 0)::int
    into v_live
  from public.live_reservation_requests r
  join public.live_items li on li.id = r.live_item_id
  where r.status = 'accepted'
    and coalesce(li.product_id, li.checkout_product_id) = p_product_id
    and not exists (
      -- C7-F-012: só cobrir se a encomenda paga está ligada a ESTE hold
      -- (não qualquer compra do mesmo SKU pelo mesmo buyer)
      select 1 from public.orders o
      where o.buyer_id = r.buyer_id
        and (
          public.batata_order_status_is_sold_fulfilled(o.status)
          or coalesce(o.stock_units_applied, 0) > 0
        )
        and (
          o.live_item_id = r.live_item_id
          or exists (
            -- holds liga-se via attempt_id ↔ orders.checkout_attempt_id (não há h.order_id)
            select 1 from public.commerce_checkout_holds h
            where h.reservation_request_id = r.id
              and h.attempt_id is not null
              and h.attempt_id = o.checkout_attempt_id
          )
        )
    );

  select coalesce(count(*)::int, 0)
    into v_raffle
  from public.live_raffle_winners w
  join public.live_raffles rf on rf.id = w.raffle_id
  join public.live_items li on li.id = rf.live_item_id
  where coalesce(li.product_id, li.checkout_product_id) = p_product_id
    and lower(trim(coalesce(rf.status, ''))) = 'drawn'
    and not exists (
      select 1 from public.orders o
      where o.live_raffle_id = rf.id
        and o.buyer_id = w.user_id
        and lower(trim(coalesce(o.status, ''))) in (
          'premio_rifa', 'pago', 'enviado', 'entregue', 'concluido',
          'aguarda_pagamento', 'aguarda_confirmacao', 'reservado'
        )
    );

  select coalesce(sum(h.quantity), 0)::int
    into v_tech
  from public.commerce_checkout_holds h
  where h.product_id = p_product_id
    and h.status = 'active'
    and h.covers_guaranteed = false
    and h.expires_at > timezone('utc', now());

  return v_held + v_live + v_raffle + v_tech;
end;
$function$;

-- ---------------------------------------------------------------------------
-- C7-F-010: reforçar — pending NUNCA em cross-block (já era o contrato)
-- ---------------------------------------------------------------------------
create or replace function public.batata_lrr_counts_in_cross_block(p_status text, p_request_kind text)
returns boolean
language sql
immutable
as $function$
  select lower(trim(coalesce(p_status, ''))) = 'accepted'
    and lower(trim(coalesce(p_request_kind, ''))) is distinct from 'bag_hold_none';
$function$;

-- ---------------------------------------------------------------------------
-- C7-F-006: sanitize notes + payment_in_progress ignora tags forjadas sem order real
-- ---------------------------------------------------------------------------
create or replace function public.batata_sanitize_reservation_notes(p_notes text)
returns text
language sql
immutable
as $$
  select nullif(
    trim(
      regexp_replace(
        regexp_replace(
          coalesce(p_notes, ''),
          'stripe_checkout:\S+',
          '',
          'gi'
        ),
        'checkout_attempt:\S+',
        '',
        'gi'
      )
    ),
    ''
  );
$$;

create or replace function public.batata_lrr_guard_notes_client()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
begin
  if coalesce(auth.role(), '') = 'authenticated' then
    if TG_OP = 'INSERT' then
      NEW.notes := public.batata_sanitize_reservation_notes(NEW.notes);
    elsif TG_OP = 'UPDATE' then
      if NEW.notes is distinct from OLD.notes then
        -- JWT não pode injectar tags de pagamento
        if coalesce(NEW.notes, '') ~* 'stripe_checkout:|checkout_attempt:' then
          NEW.notes := public.batata_sanitize_reservation_notes(NEW.notes);
        end if;
      end if;
    end if;
  end if;
  return NEW;
end;
$fn$;

drop trigger if exists trg_batata_lrr_guard_notes_client on public.live_reservation_requests;
create trigger trg_batata_lrr_guard_notes_client
  before insert or update of notes on public.live_reservation_requests
  for each row execute function public.batata_lrr_guard_notes_client();

-- ---------------------------------------------------------------------------
-- C7-F-011: cooldown cancel voluntário (24h) antes de novo accepted no mesmo seller
-- ---------------------------------------------------------------------------
create table if not exists public.buyer_guaranteed_cancel_log (
  id bigserial primary key,
  buyer_id uuid not null,
  seller_id uuid not null,
  live_item_id uuid null,
  reservation_request_id uuid null,
  created_at timestamptz not null default timezone('utc', now())
);
create index if not exists buyer_guaranteed_cancel_log_buyer_seller_idx
  on public.buyer_guaranteed_cancel_log (buyer_id, seller_id, created_at desc);
alter table public.buyer_guaranteed_cancel_log enable row level security;
revoke all on table public.buyer_guaranteed_cancel_log from public, anon, authenticated;
grant all on table public.buyer_guaranteed_cancel_log to service_role;

create or replace function public.batata_buyer_cancel_cooldown_active(
  p_buyer_id uuid,
  p_seller_id uuid,
  p_window interval default interval '24 hours'
)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.buyer_guaranteed_cancel_log l
    where l.buyer_id = p_buyer_id
      and l.seller_id = p_seller_id
      and l.created_at > timezone('utc', now()) - p_window
  );
$$;

-- ---------------------------------------------------------------------------
-- C7-F-014: lock price/qty com holds accepted
-- ---------------------------------------------------------------------------
create or replace function public.batata_products_guard_active_holds()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_role text := coalesce(auth.role(), '');
  v_has boolean := false;
begin
  if v_role is distinct from 'authenticated' then
    return NEW;
  end if;
  if TG_OP = 'UPDATE' then
    if NEW.price is distinct from OLD.price
       or NEW.quantity is distinct from OLD.quantity then
      select exists (
        select 1
        from public.live_reservation_requests r
        join public.live_items li on li.id = r.live_item_id
        where r.status = 'accepted'
          and coalesce(li.product_id, li.checkout_product_id) = OLD.id
          and (r.expires_at is null or r.expires_at > timezone('utc', now()))
      ) into v_has;
      if v_has then
        raise exception 'product_locked_by_reservation' using errcode = 'P0001';
      end if;
    end if;
  end if;
  return NEW;
end;
$fn$;

drop trigger if exists trg_batata_products_guard_active_holds on public.products;
create trigger trg_batata_products_guard_active_holds
  before update of price, quantity on public.products
  for each row execute function public.batata_products_guard_active_holds();

create or replace function public.batata_live_items_guard_active_holds()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_role text := coalesce(auth.role(), '');
  v_has boolean := false;
begin
  if v_role is distinct from 'authenticated' then
    return NEW;
  end if;
  if TG_OP = 'UPDATE' then
    if NEW.price is distinct from OLD.price
       or NEW.quantity is distinct from OLD.quantity
       or NEW.product_id is distinct from OLD.product_id
       or NEW.checkout_product_id is distinct from OLD.checkout_product_id then
      select exists (
        select 1 from public.live_reservation_requests r
        where r.live_item_id = OLD.id
          and r.status = 'accepted'
          and (r.expires_at is null or r.expires_at > timezone('utc', now()))
      ) into v_has;
      if v_has then
        raise exception 'live_item_locked_by_reservation' using errcode = 'P0001';
      end if;
    end if;
  end if;
  return NEW;
end;
$fn$;

drop trigger if exists trg_batata_live_items_guard_active_holds on public.live_items;
create trigger trg_batata_live_items_guard_active_holds
  before update of price, quantity, product_id, checkout_product_id on public.live_items
  for each row execute function public.batata_live_items_guard_active_holds();

-- ---------------------------------------------------------------------------
-- C7-F-016: marketplace SELECT exige quantity > 0
-- ---------------------------------------------------------------------------
drop policy if exists products_select_anon_marketplace on public.products;
create policy products_select_anon_marketplace on public.products
  for select to anon
  using (
    coalesce(is_draft, false) = false
    and list_on_marketplace = true
    and coalesce(is_sold, false) = false
    and coalesce(quantity, 0) > 0
  );

drop policy if exists products_select_marketplace_or_own on public.products;
create policy products_select_marketplace_or_own on public.products
  for select to authenticated
  using (
    (
      coalesce(is_draft, false) = false
      and list_on_marketplace = true
      and coalesce(is_sold, false) = false
      and coalesce(quantity, 0) > 0
    )
    or seller_id = auth.uid()
    or exists (
      select 1 from public.orders o
      where o.product_id = products.id and o.buyer_id = auth.uid()
    )
  );

-- ---------------------------------------------------------------------------
-- C6-F-009: kinds pago/cancel/deadline só service_role (pedido delta continua seller)
-- Preserva allowlist ZIP144/149.
-- ---------------------------------------------------------------------------
create or replace function public.batata_emit_user_notification(
  p_recipient_id uuid,
  p_kind text,
  p_title text,
  p_body text,
  p_chat_id uuid default null,
  p_product_id uuid default null,
  p_offer_id uuid default null,
  p_actor_id uuid default null,
  p_dedupe_key text default null,
  p_order_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_service boolean := public.batata_notify_is_service_role();
  v_actor uuid := coalesce(p_actor_id, v_uid);
  v_kind text := lower(trim(coalesce(p_kind, '')));
  v_other uuid;
  v_buyer uuid;
  v_seller uuid;
begin
  if v_service then
    return public.batata_emit_user_notification_trusted(
      p_recipient_id, p_kind, p_title, p_body,
      p_chat_id, p_product_id, p_offer_id, v_actor, p_dedupe_key
    );
  end if;

  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  if p_recipient_id is null or v_kind = '' then
    raise exception 'invalid_args';
  end if;
  if p_recipient_id = v_uid then
    raise exception 'not_allowed: cannot notify self';
  end if;

  -- C6-F-009: factos de pagamento/cancelamento só serviço
  if v_kind in (
    'shipping_delta_paid',
    'shipping_delta_expired_cancelled',
    'ship_deadline_auto_cancelled'
  ) then
    raise exception 'kind_service_only: %', v_kind;
  end if;

  if v_kind in (
    'bundle_proposal',
    'bundle_proposal_counter',
    'bundle_purchase_request',
    'bundle_quote_ready',
    'bundle_expired',
    'bundle_quote_invalidated',
    'chat_message',
    'price_offer_outcome'
  ) then
    if p_chat_id is null then
      raise exception 'chat_id_required';
    end if;
    v_other := public.batata_notify_chat_other_party(p_chat_id, v_uid);
    if v_other is null or v_other <> p_recipient_id then
      raise exception 'not_allowed: chat party';
    end if;
  elsif v_kind in ('seguro_fleaber_paid', 'order_paid_seller', 'order_paid_buyer') then
    if p_order_id is not null then
      select buyer_id, seller_id into v_buyer, v_seller
      from public.orders where id = p_order_id;
      if v_buyer is null then
        raise exception 'order_not_found';
      end if;
      if v_uid <> v_buyer and v_uid <> v_seller then
        raise exception 'not_allowed: order party';
      end if;
      if p_recipient_id <> v_buyer and p_recipient_id <> v_seller then
        raise exception 'not_allowed: recipient not on order';
      end if;
    elsif p_chat_id is not null then
      v_other := public.batata_notify_chat_other_party(p_chat_id, v_uid);
      if v_other is null or v_other <> p_recipient_id then
        raise exception 'not_allowed: chat party';
      end if;
    else
      raise exception 'order_or_chat_required';
    end if;
  elsif v_kind = 'reservation_order_shipped' then
    if p_order_id is null then
      raise exception 'order_id_required';
    end if;
    select buyer_id, seller_id into v_buyer, v_seller
    from public.orders where id = p_order_id;
    if v_buyer is null or v_uid <> v_seller then
      raise exception 'not_allowed: only seller ships';
    end if;
    if p_recipient_id <> v_buyer then
      raise exception 'not_allowed: ship notify buyer only';
    end if;
  elsif v_kind in ('price_offer', 'price_offer_counter') then
    if p_offer_id is null then
      raise exception 'offer_id_required';
    end if;
    select buyer_id, seller_id into v_buyer, v_seller
    from public.product_offers where id = p_offer_id;
    if v_buyer is null then
      raise exception 'offer_not_found';
    end if;
    if v_uid <> v_buyer and v_uid <> v_seller then
      raise exception 'not_allowed: offer party';
    end if;
    if p_recipient_id <> v_buyer and p_recipient_id <> v_seller then
      raise exception 'not_allowed: recipient';
    end if;
  elsif v_kind = 'shipping_delta_requested' then
    if p_order_id is null then
      raise exception 'order_id_required';
    end if;
    select buyer_id, seller_id into v_buyer, v_seller
    from public.orders where id = p_order_id;
    if v_buyer is null then
      raise exception 'order_not_found';
    end if;
    if v_uid <> v_seller then
      raise exception 'not_allowed: only seller requests delta';
    end if;
    if p_recipient_id <> v_buyer then
      raise exception 'not_allowed: delta request notifies buyer';
    end if;
    if not exists (
      select 1 from public.orders o
      where o.id = p_order_id
        and lower(trim(coalesce(o.shipping_delta_status, ''))) in (
          'requested', 'pending', 'awaiting_payment', 'quoted'
        )
    ) then
      raise exception 'shipping_delta_not_requested';
    end if;
  else
    raise exception 'kind_not_allowed_for_client: %', v_kind;
  end if;

  return public.batata_emit_user_notification_trusted(
    p_recipient_id, p_kind, p_title, p_body,
    p_chat_id, p_product_id, p_offer_id, v_actor, p_dedupe_key
  );
end;
$$;

revoke all on function public.batata_emit_user_notification(
  uuid, text, text, text, uuid, uuid, uuid, uuid, text, uuid
) from public;
grant execute on function public.batata_emit_user_notification(
  uuid, text, text, text, uuid, uuid, uuid, uuid, text, uuid
) to authenticated;
grant execute on function public.batata_emit_user_notification(
  uuid, text, text, text, uuid, uuid, uuid, uuid, text, uuid
) to service_role;

notify pgrst, 'reload schema';
