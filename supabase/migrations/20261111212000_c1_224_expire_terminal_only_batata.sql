-- SUPERSEDED BY ZIP228 — ver tool/reports/228-fecho/APPLY_ORDER.md
-- ZIP224 — expire só com estado terminal Stripe seguro.
-- PREPARADO; NÃO aplicar em PROD. Supersede 20261111203000.

create table if not exists public.commerce_checkout_expire_queue (
  attempt_id uuid primary key
    references public.commerce_checkout_attempts (id) on delete cascade,
  reason text not null default 'expired',
  enqueued_at timestamptz not null default timezone('utc', now()),
  processed_at timestamptz null,
  stripe_status text null,
  result jsonb null,
  attempt_count integer not null default 0,
  last_error text null,
  next_retry_at timestamptz null,
  locked_at timestamptz null,
  lock_token uuid null
);

alter table public.commerce_checkout_expire_queue
  add column if not exists attempt_count integer not null default 0;
alter table public.commerce_checkout_expire_queue
  add column if not exists last_error text null;
alter table public.commerce_checkout_expire_queue
  add column if not exists next_retry_at timestamptz null;
alter table public.commerce_checkout_expire_queue
  add column if not exists locked_at timestamptz null;
alter table public.commerce_checkout_expire_queue
  add column if not exists lock_token uuid null;

revoke all on table public.commerce_checkout_expire_queue from public, anon, authenticated;
grant select, insert, update, delete on table public.commerce_checkout_expire_queue to service_role;

alter table public.commerce_checkout_expire_queue enable row level security;

-- Estados Stripe terminais seguros que autorizam cancelar localmente.
create or replace function public.batata_stripe_expire_status_is_terminal_safe(p_status text)
returns boolean
language sql
immutable
as $function$
  select lower(trim(coalesce(p_status, ''))) in (
    'session_expired',
    'pi_canceled',
    'no_stripe_objects'
  );
$function$;

revoke all on function public.batata_stripe_expire_status_is_terminal_safe(text)
  from public, anon, authenticated;
grant execute on function public.batata_stripe_expire_status_is_terminal_safe(text)
  to service_role;

create or replace function public.batata_expire_commerce_attempt_after_stripe(
  p_attempt_id uuid,
  p_stripe_status text default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_role text := coalesce(auth.role(), '');
  v_att public.commerce_checkout_attempts%rowtype;
  v_h int := 0;
  v_o int := 0;
  v_st text := lower(trim(coalesce(p_stripe_status, '')));
begin
  if v_role is distinct from 'service_role' then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if p_attempt_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_args');
  end if;

  -- Pago confirmado → nunca cancelar.
  if v_st in ('paid', 'complete', 'payment_succeeded', 'succeeded') then
    if not public.batata_stripe_has_verified_op(
      'checkout_paid_skip_expire', p_attempt_id::text, null, null, null, null, p_attempt_id
    ) then
      return jsonb_build_object('ok', false, 'error', 'stripe_paid_skip_not_verified');
    end if;
    update public.commerce_checkout_expire_queue
    set processed_at = timezone('utc', now()),
        stripe_status = v_st,
        last_error = null,
        locked_at = null,
        lock_token = null,
        result = jsonb_build_object('ok', true, 'skipped', true, 'reason', 'paid')
    where attempt_id = p_attempt_id;
    return jsonb_build_object('ok', true, 'skipped', true, 'reason', 'paid');
  end if;

  -- ZIP224: rejeitar open / unpaid / processing / etc.
  if not public.batata_stripe_expire_status_is_terminal_safe(v_st) then
    return jsonb_build_object(
      'ok', false,
      'error', 'stripe_status_not_terminal_safe',
      'status', v_st
    );
  end if;

  if not public.batata_stripe_has_verified_op(
    'checkout_expire_ok', p_attempt_id::text, null, null, null, null, p_attempt_id
  ) then
    return jsonb_build_object('ok', false, 'error', 'stripe_expire_not_verified');
  end if;

  -- Payload da prova deve referir o mesmo status terminal.
  if not exists (
    select 1 from public.batata_stripe_verified_ops v
    where v.op_kind = 'checkout_expire_ok'
      and v.stripe_object_id = p_attempt_id::text
      and v.attempt_id = p_attempt_id
      and lower(trim(coalesce(v.payload->>'stripe_status', ''))) = v_st
  ) then
    return jsonb_build_object('ok', false, 'error', 'expire_proof_status_mismatch');
  end if;

  select * into v_att
  from public.commerce_checkout_attempts
  where id = p_attempt_id
  for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;

  if v_att.status = 'payment_succeeded' then
    return jsonb_build_object('ok', true, 'skipped', true, 'reason', 'already_succeeded');
  end if;

  update public.commerce_checkout_holds
  set status = 'released', released_at = timezone('utc', now())
  where attempt_id = p_attempt_id and status = 'active';
  get diagnostics v_h = row_count;

  update public.commerce_checkout_attempts
  set status = 'timed_out', updated_at = timezone('utc', now())
  where id = p_attempt_id
    and status is distinct from 'payment_succeeded';

  update public.orders o
  set status = 'cancelado', expiry_reason = 'payment_processing'
  where o.checkout_attempt_id = p_attempt_id
    and lower(trim(coalesce(o.status, ''))) in (
      'reserva_pendente', 'pendente', 'aguarda_pagamento',
      'aguarda_confirmacao', 'reservado'
    );
  get diagnostics v_o = row_count;

  update public.commerce_checkout_expire_queue
  set processed_at = timezone('utc', now()),
      stripe_status = v_st,
      last_error = null,
      locked_at = null,
      lock_token = null,
      result = jsonb_build_object('ok', true, 'holds_released', v_h, 'orders_cancelled', v_o)
  where attempt_id = p_attempt_id;

  return jsonb_build_object(
    'ok', true, 'holds_released', v_h, 'orders_cancelled', v_o, 'status', 'timed_out'
  );
end;
$function$;

revoke all on function public.batata_expire_commerce_attempt_after_stripe(uuid, text)
  from public, anon, authenticated;
grant execute on function public.batata_expire_commerce_attempt_after_stripe(uuid, text)
  to service_role;

-- Sweep: NUNCA cancela payment_processing / objectos Stripe — só enfileira.
-- drafted sem Stripe IDs → expire directo (sem sessão aberta possível).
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
  if v_role is distinct from 'service_role' then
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
      or lower(trim(coalesce(r.status, ''))) = 'payment_processing';

    if v_has_stripe then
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

    -- Sem Stripe: expire local (draft abandonado).
    update public.commerce_checkout_holds
    set status = 'released', released_at = timezone('utc', now())
    where attempt_id = r.id and status = 'active';
    get diagnostics v_h = row_count;

    update public.commerce_checkout_attempts
    set status = 'timed_out', updated_at = timezone('utc', now())
    where id = r.id and status is distinct from 'payment_succeeded';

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

-- Claim atómico para Edge (idempotência / concorrência).
create or replace function public.batata_expire_queue_claim(
  p_limit integer default 20,
  p_lock_seconds integer default 60
)
returns setof public.commerce_checkout_expire_queue
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_role text := coalesce(auth.role(), '');
  v_token uuid := gen_random_uuid();
  v_lim int := greatest(1, least(coalesce(p_limit, 20), 100));
  v_lock int := greatest(15, least(coalesce(p_lock_seconds, 60), 300));
begin
  if v_role is distinct from 'service_role' then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  with picked as (
    select attempt_id
    from public.commerce_checkout_expire_queue
    where processed_at is null
      and (locked_at is null
           or locked_at < timezone('utc', now()) - make_interval(secs => v_lock))
      and (next_retry_at is null or next_retry_at <= timezone('utc', now()))
      and attempt_count < 25
    order by enqueued_at asc
    limit v_lim
    for update skip locked
  )
  update public.commerce_checkout_expire_queue q
  set locked_at = timezone('utc', now()),
      lock_token = v_token,
      attempt_count = q.attempt_count + 1,
      next_retry_at = timezone('utc', now()) + make_interval(secs => v_lock)
  from picked
  where q.attempt_id = picked.attempt_id;

  return query
  select * from public.commerce_checkout_expire_queue
  where lock_token = v_token and processed_at is null;
end;
$function$;

revoke all on function public.batata_expire_queue_claim(integer, integer)
  from public, anon, authenticated;
grant execute on function public.batata_expire_queue_claim(integer, integer)
  to service_role;

create or replace function public.batata_expire_queue_mark_error(
  p_attempt_id uuid,
  p_lock_token uuid,
  p_error text,
  p_backoff_seconds integer default 120
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if coalesce(auth.role(), '') is distinct from 'service_role' then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  update public.commerce_checkout_expire_queue
  set last_error = left(coalesce(p_error, 'error'), 2000),
      locked_at = null,
      lock_token = null,
      next_retry_at = timezone('utc', now())
        + make_interval(secs => greatest(30, least(coalesce(p_backoff_seconds, 120), 3600)))
  where attempt_id = p_attempt_id
    and lock_token is not distinct from p_lock_token
    and processed_at is null;
  return jsonb_build_object('ok', true);
end;
$function$;

revoke all on function public.batata_expire_queue_mark_error(uuid, uuid, text, integer)
  from public, anon, authenticated;
grant execute on function public.batata_expire_queue_mark_error(uuid, uuid, text, integer)
  to service_role;

do $cron_setup$
declare
  v_jobid bigint;
begin
  if not exists (select 1 from pg_extension where extname = 'pg_cron') then
    raise notice 'pg_cron ausente — skip';
    return;
  end if;
  select j.jobid into v_jobid from cron.job j
  where j.jobname = 'batata_expire_stale_commerce_checkouts' limit 1;
  if v_jobid is not null then
    perform cron.unschedule(v_jobid);
  end if;
  perform cron.schedule(
    'batata_expire_stale_commerce_checkouts',
    '*/10 * * * *',
    $job$select public.batata_expire_stale_commerce_checkouts(100);$job$
  );
exception when others then
  raise notice 'cron sweep deferred: %', sqlerrm;
end;
$cron_setup$;

notify pgrst, 'reload schema';
