-- C1 ZIP 246 / C8 F-245-N05 + D10 F004 (dedupe)
-- Root: batata_product_held_qty counts status=active without released_at IS NULL.
-- Holds can be active+released_at (incomplete release) → phantom stock → Hub empty.
-- Fix: held_qty ignores released_at; heal zombies; CHECK prevent recurrence.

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
      'cancelado', 'cancelled', 'rejected', 'expired', 'cancelado_reembolsado'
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
      select 1 from public.orders o
      where o.buyer_id = r.buyer_id
        and (
          public.batata_order_status_is_sold_fulfilled(o.status)
          or coalesce(o.stock_units_applied, 0) > 0
        )
        and (
          o.live_item_id = r.live_item_id
          or exists (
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

  -- ZIP246: released_at set ⇒ já não bloqueia stock (mesmo se status residual = active).
  select coalesce(sum(h.quantity), 0)::int
    into v_tech
  from public.commerce_checkout_holds h
  where h.product_id = p_product_id
    and h.status = 'active'
    and h.released_at is null
    and h.covers_guaranteed = false
    and h.expires_at > timezone('utc', now());

  return v_held + v_live + v_raffle + v_tech;
end;
$function$;

comment on function public.batata_product_held_qty(uuid, uuid, uuid[]) is
  'ZIP246: tech holds require released_at IS NULL; cancelado_reembolsado excluded from order holds';

-- Heal zombies (status inconsistency only — no money mutate).
update public.commerce_checkout_holds
set status = 'released'
where status = 'active'
  and released_at is not null;

-- Prevent active+released_at recurrence.
do $chk$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'commerce_checkout_holds_active_unreleased_chk'
      and conrelid = 'public.commerce_checkout_holds'::regclass
  ) then
    alter table public.commerce_checkout_holds
      add constraint commerce_checkout_holds_active_unreleased_chk
      check (
        status is distinct from 'active'
        or released_at is null
      ) not valid;
    -- Validate after heal above.
    alter table public.commerce_checkout_holds
      validate constraint commerce_checkout_holds_active_unreleased_chk;
  end if;
end;
$chk$;

notify pgrst, 'reload schema';
