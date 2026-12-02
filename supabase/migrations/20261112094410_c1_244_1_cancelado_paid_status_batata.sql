-- C1 ZIP 244.1 A / C8-243-N02 (P1-MONEY-STATE-CANCELADO-PAID)
-- Problem: plain `cancelado` overloaded abandonment AND post-refund money state
-- (amount_paid_cents>0 + stripe_refund_id) with stock_units_applied often null.
-- Fix: additive terminal status `cancelado_reembolsado` on orders_status_batata_check;
-- heal refunded+paid rows; finalize_refund writes the new status; durable
-- expire-queue GC for orders already pago (do not cancel valid payments).
-- Does NOT enable LIVE Stripe / does NOT flip batata_edge_job_config.enabled.
-- Reversible: restore prior CHECK + function bodies; flip healed rows back to cancelado.

-- ---------------------------------------------------------------------------
-- 1) CHECK: add cancelado_reembolsado (preserve live allow-list exactly + new)
-- ---------------------------------------------------------------------------
alter table public.orders drop constraint if exists orders_status_batata_check;

alter table public.orders
  add constraint orders_status_batata_check
  check (
    status is null
    or status = any (array[
      'reserva_pendente'::text,
      'reservado'::text,
      'pendente'::text,
      'aguarda_confirmacao'::text,
      'pago'::text,
      'premio_rifa'::text,
      'enviado'::text,
      'entregue'::text,
      'concluido'::text,
      'cancelado'::text,
      'cancelado_reembolsado'::text,
      'pedido_devolucao'::text,
      'em_devolucao'::text,
      'devolucao_entregue'::text,
      'disputa_devolucao_vendedor'::text,
      'devolvida'::text
    ])
  );

comment on constraint orders_status_batata_check on public.orders is
  'ZIP244.1: cancelado_reembolsado = terminal pós-reembolso com dinheiro (amount_paid>0 + refund). Plain cancelado = abandono sem cobrir/reembolsar.';

-- ---------------------------------------------------------------------------
-- 2) Invariant docs (stock flag is stock_units_applied, not boolean)
-- ---------------------------------------------------------------------------
comment on column public.orders.stock_units_applied is
  'ZIP244.1 invariant: units of product qty consumed at settle. Refund/cancelado_reembolsado may be 0/null if stock never applied (hold released without consume). Never wipe amount_paid_cents when refunding.';

comment on column public.orders.stripe_refund_id is
  'When set with amount_paid_cents>0, order.status should be cancelado_reembolsado (or devolvida), not plain cancelado.';

-- ---------------------------------------------------------------------------
-- 3) Wallet trigger: treat cancelado_reembolsado like cancelado
-- ---------------------------------------------------------------------------
create or replace function public.batata_wallet_order_status_trigger()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_old text;
  v_new text;
  v_had_wallet boolean := false;
begin
  v_old := lower(trim(coalesce(old.status, '')));
  v_new := lower(trim(coalesce(new.status, '')));

  if v_new = 'devolvida' then
    perform public.batata_refund_buyer_wallet_for_order(new.id);
  end if;

  if v_new in (
       'cancelado', 'cancelada', 'cancelled', 'canceled', 'cancelado_reembolsado', 'reembolsado'
     )
     and v_new is distinct from v_old then
    v_had_wallet :=
      new.wallet_release_processed_at is not null
      or exists (
        select 1 from public.wallet_transactions wt
        where wt.order_id = new.id and wt.type = 'venda'
      );

    if v_had_wallet then
      perform public.batata_clawback_seller_wallet_for_order(new.id);
    end if;

    if v_had_wallet
       or new.wallet_refund_processed_at is not null
       or coalesce(new.amount_paid_cents, 0) > 0
       or coalesce(new.stripe_payment_intent_id, '') <> '' then
      perform set_config('batata.allow_internal_order_cols', '1', true);
      update public.orders o
      set wallet_refund_processed_at = coalesce(o.wallet_refund_processed_at, now()),
          wallet_release_processed_at = coalesce(o.wallet_release_processed_at, now())
      where o.id = new.id;
    end if;
  end if;

  return new;
end;
$function$;

-- ---------------------------------------------------------------------------
-- 4) Finalize refund → cancelado_reembolsado (keep devolvida path)
-- ---------------------------------------------------------------------------
create or replace function public.batata_finalize_stripe_order_refund(
  p_order_id uuid,
  p_refund_id text,
  p_payment_intent_id text default null,
  p_session_id text default null,
  p_amount_cents integer default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_role text := coalesce(auth.role(), '');
  v_order public.orders%rowtype;
  v_status text;
  v_terminal text;
  v_refund text := nullif(trim(coalesce(p_refund_id, '')), '');
begin
  if v_role is distinct from 'service_role' then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if p_order_id is null or v_refund is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_args');
  end if;
  if p_amount_cents is null or p_amount_cents <= 0 then
    return jsonb_build_object('ok', false, 'error', 'amount_cents_required');
  end if;
  if v_refund !~ '^re_[A-Za-z0-9]+' then
    return jsonb_build_object('ok', false, 'error', 'invalid_refund_id_format');
  end if;

  if not public.batata_stripe_has_verified_op(
    'refund', v_refund, p_order_id, null, p_amount_cents, null, null
  ) then
    return jsonb_build_object('ok', false, 'error', 'stripe_refund_not_verified');
  end if;

  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'order_not_found');
  end if;

  if nullif(trim(coalesce(p_payment_intent_id, '')), '') is not null
     and nullif(trim(coalesce(v_order.stripe_payment_intent_id, '')), '') is not null
     and trim(p_payment_intent_id) is distinct from trim(v_order.stripe_payment_intent_id)
  then
    return jsonb_build_object('ok', false, 'error', 'payment_intent_mismatch');
  end if;

  v_status := lower(trim(coalesce(v_order.status, '')));
  -- ZIP244.1: money+refund terminal is cancelado_reembolsado (not plain cancelado).
  v_terminal := case
    when v_status = 'devolvida' then 'devolvida'
    else 'cancelado_reembolsado'
  end;

  perform set_config('batata.allow_internal_order_cols', '1', true);

  if nullif(trim(coalesce(v_order.stripe_refund_id, '')), '') is not null then
    if v_order.stripe_refund_id is distinct from v_refund then
      return jsonb_build_object('ok', false, 'error', 'refund_id_mismatch');
    end if;
    if v_status is distinct from v_terminal
       and v_status not in (
         'devolvida', 'cancelado_reembolsado', 'reembolsado', 'cancelada'
       ) then
      update public.orders
      set
        status = v_terminal,
        stripe_refunded_at = coalesce(stripe_refunded_at, now()),
        stripe_payment_intent_id = coalesce(
          nullif(trim(coalesce(p_payment_intent_id, '')), ''),
          stripe_payment_intent_id
        ),
        stripe_checkout_session_id = coalesce(
          nullif(trim(coalesce(p_session_id, '')), ''),
          stripe_checkout_session_id
        ),
        amount_paid_cents = coalesce(amount_paid_cents, p_amount_cents)
      where id = p_order_id;
    end if;
    return jsonb_build_object(
      'ok', true, 'idempotent', true, 'already_refunded', true,
      'refund_id', v_order.stripe_refund_id, 'status', v_terminal
    );
  end if;

  update public.orders
  set
    stripe_refund_id = v_refund,
    stripe_refunded_at = coalesce(stripe_refunded_at, now()),
    stripe_payment_intent_id = coalesce(
      nullif(trim(coalesce(p_payment_intent_id, '')), ''),
      stripe_payment_intent_id
    ),
    stripe_checkout_session_id = coalesce(
      nullif(trim(coalesce(p_session_id, '')), ''),
      stripe_checkout_session_id
    ),
    amount_paid_cents = coalesce(amount_paid_cents, p_amount_cents),
    status = v_terminal
  where id = p_order_id;

  return jsonb_build_object(
    'ok', true, 'idempotent', false, 'already_refunded', false,
    'refund_id', v_refund, 'status', v_terminal
  );
end;
$function$;

revoke all on function public.batata_finalize_stripe_order_refund(uuid, text, text, text, integer)
  from public, anon, authenticated;
grant execute on function public.batata_finalize_stripe_order_refund(uuid, text, text, text, integer)
  to service_role;

-- ---------------------------------------------------------------------------
-- 5) Heal: cancelado + amount_paid>0 + stripe_refund present → cancelado_reembolsado
--    Does NOT wipe money / refund ids / stock_units_applied.
-- ---------------------------------------------------------------------------
do $$
declare
  v_n int := 0;
begin
  perform set_config('batata.allow_internal_order_cols', '1', true);
  update public.orders o
  set status = 'cancelado_reembolsado'
  where lower(trim(coalesce(o.status, ''))) = 'cancelado'
    and coalesce(o.amount_paid_cents, 0) > 0
    and nullif(trim(coalesce(o.stripe_refund_id, '')), '') is not null
    and trim(o.stripe_refund_id) like 're_%';
  get diagnostics v_n = row_count;
  raise notice 'ZIP244.1 healed cancelado→cancelado_reembolsado rows=%', v_n;
end $$;

-- ---------------------------------------------------------------------------
-- 6) Expire queue: already-pago reconcile (SQL path; no LIVE; no cancel)
-- ---------------------------------------------------------------------------
create or replace function public.batata_expire_queue_gc_order_already_pago(
  p_limit integer default 50
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_role text := coalesce(auth.role(), '');
  v_lim int := greatest(1, least(coalesce(p_limit, 50), 200));
  r record;
  v_n int := 0;
  v_holds int := 0;
  v_pi text;
  v_cs text;
  v_order_id uuid;
  v_details jsonb := '[]'::jsonb;
begin
  if v_role is distinct from 'service_role'
     and current_user is distinct from 'postgres' then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  for r in
    select q.attempt_id, a.status as attempt_status,
           a.stripe_checkout_session_id as a_cs,
           a.stripe_payment_intent_id as a_pi
    from public.commerce_checkout_expire_queue q
    join public.commerce_checkout_attempts a on a.id = q.attempt_id
    where q.processed_at is null
      and exists (
        select 1
        from public.orders o
        where o.checkout_attempt_id = q.attempt_id
          and lower(trim(coalesce(o.status, ''))) = 'pago'
          and coalesce(o.amount_paid_cents, 0) > 0
          and (
            trim(coalesce(o.stripe_checkout_session_id, '')) like 'cs_%'
            or trim(coalesce(o.stripe_payment_intent_id, '')) like 'pi_%'
          )
      )
    order by q.enqueued_at asc nulls first
    limit v_lim
    for update of q skip locked
  loop
    select o.id,
           nullif(trim(coalesce(o.stripe_payment_intent_id, '')), ''),
           nullif(trim(coalesce(o.stripe_checkout_session_id, '')), '')
      into v_order_id, v_pi, v_cs
    from public.orders o
    where o.checkout_attempt_id = r.attempt_id
      and lower(trim(coalesce(o.status, ''))) = 'pago'
      and coalesce(o.amount_paid_cents, 0) > 0
    order by o.created_at desc nulls last
    limit 1;

    -- Backfill attempt Stripe refs + mark succeeded (never cancel pago).
    update public.commerce_checkout_attempts a
    set status = 'payment_succeeded',
        stripe_payment_intent_id = coalesce(
          nullif(trim(coalesce(a.stripe_payment_intent_id, '')), ''),
          v_pi
        ),
        stripe_checkout_session_id = coalesce(
          nullif(trim(coalesce(a.stripe_checkout_session_id, '')), ''),
          v_cs
        ),
        updated_at = timezone('utc', now())
    where a.id = r.attempt_id
      and lower(trim(coalesce(a.status, ''))) is distinct from 'payment_succeeded';

    -- Stock already applied on paid order → consume leftover active holds.
    update public.commerce_checkout_holds h
    set status = 'consumed',
        consumed_at = coalesce(h.consumed_at, timezone('utc', now()))
    where h.attempt_id = r.attempt_id
      and h.status = 'active';
    get diagnostics v_holds = row_count;

    update public.commerce_checkout_expire_queue q
    set processed_at = timezone('utc', now()),
        reason = 'reconciled_order_already_pago',
        stripe_status = 'paid',
        last_error = null,
        locked_at = null,
        lock_token = null,
        result = jsonb_build_object(
          'ok', true,
          'reason', 'reconciled_order_already_pago',
          'order_id', v_order_id,
          'holds_consumed', v_holds,
          'source', 'batata_expire_queue_gc_order_already_pago'
        )
    where q.attempt_id = r.attempt_id
      and q.processed_at is null;

    v_n := v_n + 1;
    v_details := v_details || jsonb_build_array(jsonb_build_object(
      'attempt_id', r.attempt_id,
      'order_id', v_order_id,
      'holds_consumed', v_holds,
      'prior_attempt_status', r.attempt_status
    ));
  end loop;

  return jsonb_build_object(
    'ok', true,
    'reconciled_order_already_pago', v_n,
    'limit', v_lim,
    'details', v_details
  );
end;
$function$;

revoke all on function public.batata_expire_queue_gc_order_already_pago(integer)
  from public, anon, authenticated;
grant execute on function public.batata_expire_queue_gc_order_already_pago(integer)
  to service_role;
do $$
begin
  begin
    execute 'grant execute on function public.batata_expire_queue_gc_order_already_pago(integer) to postgres';
  exception when others then null;
  end;
  begin
    execute 'grant execute on function public.batata_expire_queue_gc_order_already_pago(integer) to supabase_admin';
  exception when others then null;
  end;
end $$;

comment on function public.batata_expire_queue_gc_order_already_pago(integer) is
  'ZIP244.1: drain expire_queue when linked order is already pago+money+cs_/pi_. Marks attempt payment_succeeded, consumes active holds, never cancels. No LIVE.';

-- Wire into expire sweep + invoke (GC already-pago after terminal-no-stripe).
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
    'gc_terminal_no_stripe', coalesce((v_gc->>'gc_terminal_no_stripe')::int, 0),
    'gc_order_already_pago', coalesce((v_gc_pago->>'reconciled_order_already_pago')::int, 0)
  );
end;
$function$;

revoke all on function public.batata_expire_stale_commerce_checkouts(integer)
  from public, anon, authenticated;
grant execute on function public.batata_expire_stale_commerce_checkouts(integer)
  to service_role;

create or replace function public.batata_invoke_reconcile_stale_checkouts()
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'net', 'extensions', 'vault'
as $function$
declare
  v_cfg public.batata_edge_job_config%rowtype;
  v_base text;
  v_key text;
  v_url text;
  v_req_id bigint;
  v_gc jsonb;
  v_gc_pago jsonb;
  v_open int := 0;
begin
  if not public.batata_is_cron_or_service_executor() then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  begin
    v_gc := public.batata_expire_queue_gc_terminal_no_stripe(500);
  exception when others then
    v_gc := jsonb_build_object('ok', false, 'error', sqlerrm);
  end;

  begin
    v_gc_pago := public.batata_expire_queue_gc_order_already_pago(50);
  exception when others then
    v_gc_pago := jsonb_build_object('ok', false, 'error', sqlerrm);
  end;

  select count(*)::int into v_open
  from public.commerce_checkout_expire_queue
  where processed_at is null;

  select * into v_cfg
  from public.batata_edge_job_config
  where job_name = 'reconcile_stale_checkouts';

  if not found or not v_cfg.enabled then
    return jsonb_build_object(
      'ok', false,
      'error', 'job_disabled',
      'gc', v_gc,
      'gc_order_already_pago', v_gc_pago,
      'expire_queue_open', v_open
    );
  end if;

  if v_open = 0 then
    return jsonb_build_object(
      'ok', true,
      'skipped', true,
      'reason', 'queue_empty_after_gc',
      'gc', v_gc,
      'gc_order_already_pago', v_gc_pago,
      'expire_queue_open', 0
    );
  end if;

  v_base := public.batata_vault_secret(v_cfg.vault_url_secret_name);
  if v_base is null then
    v_base := nullif(trim(coalesce(
      current_setting('app.settings.supabase_url', true), ''
    )), '');
  end if;

  v_key := public.batata_vault_secret(v_cfg.vault_service_key_secret_name);
  if v_key is null then
    v_key := nullif(trim(coalesce(
      current_setting('app.settings.service_role_key', true), ''
    )), '');
  end if;

  if v_base is null or v_key is null then
    return jsonb_build_object(
      'ok', false,
      'error', 'missing_vault_secrets',
      'gc', v_gc,
      'gc_order_already_pago', v_gc_pago,
      'expire_queue_open', v_open,
      'hint', format(
        'Criar secrets Vault "%s" e "%s" (ou GUC temporário). Nunca JWT de utilizador.',
        v_cfg.vault_url_secret_name, v_cfg.vault_service_key_secret_name
      )
    );
  end if;

  if v_key like 'eyJ%' then
    null;
  elsif v_key like 'sb_publishable%' or length(v_key) < 20 then
    return jsonb_build_object(
      'ok', false,
      'error', 'invalid_service_key_material',
      'gc', v_gc,
      'gc_order_already_pago', v_gc_pago,
      'expire_queue_open', v_open
    );
  end if;

  v_url := rtrim(v_base, '/') || v_cfg.function_path;

  begin
    select net.http_post(
      url := v_url,
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'Authorization', 'Bearer ' || v_key
      ),
      body := jsonb_build_object(
        'source', 'pg_cron',
        'job', 'reconcile_stale_checkouts'
      )
    ) into v_req_id;
  exception when undefined_function then
    return jsonb_build_object(
      'ok', false,
      'error', 'pg_net_unavailable',
      'gc', v_gc,
      'gc_order_already_pago', v_gc_pago,
      'expire_queue_open', v_open,
      'hint', 'Activar pg_net ou Scheduled Edge Function nativa'
    );
  when others then
    return jsonb_build_object(
      'ok', false,
      'error', sqlerrm,
      'gc', v_gc,
      'gc_order_already_pago', v_gc_pago,
      'expire_queue_open', v_open
    );
  end;

  return jsonb_build_object(
    'ok', true,
    'request_id', v_req_id,
    'gc', v_gc,
    'gc_order_already_pago', v_gc_pago,
    'expire_queue_open', v_open
  );
end;
$function$;

revoke all on function public.batata_invoke_reconcile_stale_checkouts()
  from public, anon, authenticated;
grant execute on function public.batata_invoke_reconcile_stale_checkouts()
  to service_role;
do $$
begin
  begin
    execute 'grant execute on function public.batata_invoke_reconcile_stale_checkouts() to postgres';
  exception when others then null;
  end;
  begin
    execute 'grant execute on function public.batata_invoke_reconcile_stale_checkouts() to supabase_admin';
  exception when others then null;
  end;
end $$;

notify pgrst, 'reload schema';
