-- SUPERSEDED BY ZIP224 — NÃO aplicar; ver tool/reports/224-fecho/APPLY_ORDER.md
-- ZIP223 — expire holds: reconciliar Stripe antes de cancelar payment_processing.
-- Cron com sintaxe válida. PREPARADO; NÃO aplicar em PROD sem autorização.
-- Supersede 20261111193000 expire/cron (mantém dispute/truncate noutro ficheiro se já existir).

create table if not exists public.commerce_checkout_expire_queue (
  attempt_id uuid primary key
    references public.commerce_checkout_attempts (id) on delete cascade,
  reason text not null default 'expired',
  enqueued_at timestamptz not null default timezone('utc', now()),
  processed_at timestamptz null,
  stripe_status text null,
  result jsonb null
);

revoke all on table public.commerce_checkout_expire_queue from public, anon, authenticated;
grant select, insert, update, delete on table public.commerce_checkout_expire_queue to service_role;

alter table public.commerce_checkout_expire_queue enable row level security;

-- Liberta um attempt já reconciliado (prova checkout_expire_ok).
create or replace function public.batata_expire_commerce_attempt_after_stripe(
  p_attempt_id uuid,
  p_stripe_status text default 'unpaid'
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
  v_status text;
begin
  if v_role is distinct from 'service_role' then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if p_attempt_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_args');
  end if;

  -- Prova: Edge leu Stripe (open/expired/unpaid) OU confirmou paid→skip.
  if lower(trim(coalesce(p_stripe_status, ''))) in ('paid', 'complete', 'payment_succeeded') then
    if not public.batata_stripe_has_verified_op(
      'checkout_paid_skip_expire', p_attempt_id::text, null, null, null, null, p_attempt_id
    ) then
      return jsonb_build_object('ok', false, 'error', 'stripe_paid_skip_not_verified');
    end if;
    update public.commerce_checkout_expire_queue
    set processed_at = timezone('utc', now()),
        stripe_status = p_stripe_status,
        result = jsonb_build_object('ok', true, 'skipped', true, 'reason', 'paid')
    where attempt_id = p_attempt_id;
    return jsonb_build_object('ok', true, 'skipped', true, 'reason', 'paid');
  end if;

  if not public.batata_stripe_has_verified_op(
    'checkout_expire_ok', p_attempt_id::text, null, null, null, null, p_attempt_id
  ) then
    return jsonb_build_object('ok', false, 'error', 'stripe_expire_not_verified');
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
  set status = 'released',
      released_at = timezone('utc', now())
  where attempt_id = p_attempt_id
    and status = 'active';
  get diagnostics v_h = row_count;

  v_status := 'timed_out';
  update public.commerce_checkout_attempts
  set status = v_status,
      updated_at = timezone('utc', now())
  where id = p_attempt_id
    and status is distinct from 'payment_succeeded';

  update public.orders o
  set status = 'cancelado',
      expiry_reason = 'payment_processing'
  where o.checkout_attempt_id = p_attempt_id
    and lower(trim(coalesce(o.status, ''))) in (
      'reserva_pendente', 'pendente', 'aguarda_pagamento',
      'aguarda_confirmacao', 'reservado'
    );
  get diagnostics v_o = row_count;

  update public.commerce_checkout_expire_queue
  set processed_at = timezone('utc', now()),
      stripe_status = p_stripe_status,
      result = jsonb_build_object(
        'ok', true,
        'holds_released', v_h,
        'orders_cancelled', v_o
      )
  where attempt_id = p_attempt_id;

  return jsonb_build_object(
    'ok', true,
    'holds_released', v_h,
    'orders_cancelled', v_o,
    'status', v_status
  );
end;
$function$;

revoke all on function public.batata_expire_commerce_attempt_after_stripe(uuid, text)
  from public, anon, authenticated;
grant execute on function public.batata_expire_commerce_attempt_after_stripe(uuid, text)
  to service_role;

-- Sweep: sem sessão Stripe → pode expirar directo.
-- Com payment_processing + session → só enfileira (Edge reconcilia).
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
  v_has_session boolean;
begin
  if v_role is distinct from 'service_role'
     and coalesce(current_setting('batata.commerce_engine', true), '') <> '1'
  then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  for r in
    select a.id, a.status, a.stripe_checkout_session_id, a.stripe_payment_intent_id
    from public.commerce_checkout_attempts a
    where a.expires_at is not null
      and a.expires_at < timezone('utc', now())
      and lower(trim(coalesce(a.status, ''))) in (
        'drafted',
        'payment_started_valid',
        'payment_processing',
        'awaiting_payment'
      )
    order by a.expires_at asc
    limit v_lim
    for update skip locked
  loop
    v_has_session :=
      nullif(trim(coalesce(r.stripe_checkout_session_id, '')), '') is not null
      or nullif(trim(coalesce(r.stripe_payment_intent_id, '')), '') is not null;

    -- ZIP223: payment_processing (ou qualquer com sessão Stripe) → fila, NÃO cancela.
    if lower(trim(coalesce(r.status, ''))) = 'payment_processing' or v_has_session then
      insert into public.commerce_checkout_expire_queue (attempt_id, reason)
      values (r.id, 'expired_needs_stripe_reconcile')
      on conflict (attempt_id) do nothing;
      v_queued := v_queued + 1;
      v_n := v_n + 1;
      continue;
    end if;

    update public.commerce_checkout_holds
    set status = 'released',
        released_at = timezone('utc', now())
    where attempt_id = r.id
      and status = 'active';
    get diagnostics v_h = row_count;

    update public.commerce_checkout_attempts
    set status = 'timed_out',
        updated_at = timezone('utc', now())
    where id = r.id
      and status is distinct from 'payment_succeeded';

    update public.orders o
    set status = 'cancelado',
        expiry_reason = 'payment_processing'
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
    'expired_direct', v_direct
  );
end;
$function$;

revoke all on function public.batata_expire_stale_commerce_checkouts(integer)
  from public, anon, authenticated;
grant execute on function public.batata_expire_stale_commerce_checkouts(integer)
  to service_role;

-- Cron: sintaxe válida (jobid), dollar quotes sem conflito.
do $cron_setup$
declare
  v_jobid bigint;
begin
  if not exists (select 1 from pg_extension where extname = 'pg_cron') then
    raise notice 'pg_cron ausente — skip schedule';
    return;
  end if;

  select j.jobid into v_jobid
  from cron.job j
  where j.jobname = 'batata_expire_stale_commerce_checkouts'
  limit 1;

  if v_jobid is not null then
    perform cron.unschedule(v_jobid);
  end if;

  perform cron.schedule(
    'batata_expire_stale_commerce_checkouts',
    '*/10 * * * *',
    $job$select public.batata_expire_stale_commerce_checkouts(100);$job$
  );
exception
  when undefined_table then
    raise notice 'cron.job ausente — skip schedule';
  when others then
    raise notice 'cron schedule deferred: %', sqlerrm;
end;
$cron_setup$;

notify pgrst, 'reload schema';
