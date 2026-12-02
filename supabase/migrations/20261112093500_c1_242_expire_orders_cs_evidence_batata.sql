-- C1 ZIP 242 / P0-D (RT-P0-03)
-- Expire must treat orders.stripe_checkout_session_id (cs_%) as Stripe evidence
-- even when commerce_checkout_attempts still has null session (CPI write gap).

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
begin
  if v_role is distinct from 'service_role'
     and current_user is distinct from 'postgres' then
    raise exception 'forbidden' using errcode = '42501';
  end if;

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
      -- Backfill attempt from order when missing (helps reconcile Edge).
      if nullif(trim(coalesce(r.stripe_checkout_session_id, '')), '') is null then
        update public.commerce_checkout_attempts a
        set stripe_checkout_session_id = s.sid,
            updated_at = timezone('utc', now())
        from (
          select trim(o.stripe_checkout_session_id) as sid
          from public.orders o
          where o.checkout_attempt_id = r.id
            and trim(coalesce(o.stripe_checkout_session_id, '')) like 'cs_%'
          order by o.updated_at desc nulls last
          limit 1
        ) s
        where a.id = r.id
          and s.sid is not null;
      end if;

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

  return jsonb_build_object(
    'ok', true,
    'scanned', v_n,
    'queued_for_stripe_reconcile', v_queued,
    'expired_direct_no_stripe', v_direct
  );
end;
$function$;

revoke all on function public.batata_expire_stale_commerce_checkouts(integer)
  from public, anon, authenticated;
grant execute on function public.batata_expire_stale_commerce_checkouts(integer)
  to service_role;
