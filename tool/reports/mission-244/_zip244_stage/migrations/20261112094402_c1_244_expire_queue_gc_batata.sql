-- C1 ZIP 244 / P0 C8-243-N01 (+ N04/N05)
-- Expire queue not draining: ~35 claimable rows stuck with attempt already
-- timed_out and no cs_/pi_ on attempt (Edge reconcile enabled but never claims).
-- Safe GC marks those queue rows processed; verify gains open_count/lag efficacy.
-- Does NOT enable LIVE Stripe / does NOT flip batata_edge_job_config.enabled.

-- ---------------------------------------------------------------------------
-- 1) GC: terminal attempt + no Stripe evidence on attempt OR linked orders
-- ---------------------------------------------------------------------------
create or replace function public.batata_expire_queue_gc_terminal_no_stripe(
  p_limit integer default 200
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_role text := coalesce(auth.role(), '');
  v_lim int := greatest(1, least(coalesce(p_limit, 200), 1000));
  v_n int := 0;
begin
  -- Edge JWT → service_role; pg_cron → current_user=postgres, auth.role() empty.
  if v_role is distinct from 'service_role'
     and current_user is distinct from 'postgres' then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  with candid as (
    select q.attempt_id
    from public.commerce_checkout_expire_queue q
    join public.commerce_checkout_attempts a on a.id = q.attempt_id
    where q.processed_at is null
      and lower(trim(coalesce(a.status, ''))) in (
        'timed_out',
        'cancelled',
        'canceled',
        'payment_abandoned',
        'payment_failed_technical',
        'failed'
      )
      and coalesce(nullif(trim(a.stripe_checkout_session_id), ''), '') !~* '^cs_'
      and coalesce(nullif(trim(a.stripe_payment_intent_id), ''), '') !~* '^pi_'
      and not exists (
        select 1
        from public.orders o
        where o.checkout_attempt_id = a.id
          and (
            trim(coalesce(o.stripe_checkout_session_id, '')) like 'cs_%'
            or trim(coalesce(o.stripe_payment_intent_id, '')) like 'pi_%'
          )
      )
    order by q.enqueued_at asc nulls first
    limit v_lim
    for update of q skip locked
  )
  update public.commerce_checkout_expire_queue q
  set processed_at = timezone('utc', now()),
      reason = 'gc_terminal_no_stripe',
      stripe_status = 'no_stripe_objects',
      last_error = null,
      locked_at = null,
      lock_token = null,
      result = jsonb_build_object(
        'ok', true,
        'reason', 'gc_terminal_no_stripe',
        'source', 'batata_expire_queue_gc_terminal_no_stripe'
      )
  from candid
  where q.attempt_id = candid.attempt_id
    and q.processed_at is null;

  get diagnostics v_n = row_count;

  return jsonb_build_object(
    'ok', true,
    'gc_terminal_no_stripe', v_n,
    'limit', v_lim
  );
end;
$function$;

revoke all on function public.batata_expire_queue_gc_terminal_no_stripe(integer)
  from public, anon, authenticated;
grant execute on function public.batata_expire_queue_gc_terminal_no_stripe(integer)
  to service_role;
do $$
begin
  begin
    execute 'grant execute on function public.batata_expire_queue_gc_terminal_no_stripe(integer) to postgres';
  exception when others then null;
  end;
  begin
    execute 'grant execute on function public.batata_expire_queue_gc_terminal_no_stripe(integer) to supabase_admin';
  exception when others then null;
  end;
end $$;

comment on function public.batata_expire_queue_gc_terminal_no_stripe(integer) is
  'ZIP244: mark expire-queue processed for terminal attempts with no cs_/pi_ on attempt+orders. Service/cron only.';

-- Mark a claimed row processed (Edge short-circuit; respects lock_token).
create or replace function public.batata_expire_queue_mark_gc_terminal(
  p_attempt_id uuid,
  p_lock_token uuid
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_n int := 0;
begin
  if coalesce(auth.role(), '') is distinct from 'service_role' then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  update public.commerce_checkout_expire_queue q
  set processed_at = timezone('utc', now()),
      reason = 'gc_terminal_no_stripe',
      stripe_status = 'no_stripe_objects',
      last_error = null,
      locked_at = null,
      lock_token = null,
      result = jsonb_build_object(
        'ok', true,
        'reason', 'gc_terminal_no_stripe',
        'source', 'edge_reconcile_short_circuit'
      )
  where q.attempt_id = p_attempt_id
    and q.lock_token is not distinct from p_lock_token
    and q.processed_at is null
    and exists (
      select 1
      from public.commerce_checkout_attempts a
      where a.id = p_attempt_id
        and lower(trim(coalesce(a.status, ''))) in (
          'timed_out', 'cancelled', 'canceled',
          'payment_abandoned', 'payment_failed_technical', 'failed'
        )
        and coalesce(nullif(trim(a.stripe_checkout_session_id), ''), '') !~* '^cs_'
        and coalesce(nullif(trim(a.stripe_payment_intent_id), ''), '') !~* '^pi_'
        and not exists (
          select 1 from public.orders o
          where o.checkout_attempt_id = a.id
            and (
              trim(coalesce(o.stripe_checkout_session_id, '')) like 'cs_%'
              or trim(coalesce(o.stripe_payment_intent_id, '')) like 'pi_%'
            )
        )
    );

  get diagnostics v_n = row_count;
  if v_n = 0 then
    return jsonb_build_object('ok', false, 'error', 'gc_mark_rejected');
  end if;
  return jsonb_build_object('ok', true, 'reason', 'gc_terminal_no_stripe');
end;
$function$;

revoke all on function public.batata_expire_queue_mark_gc_terminal(uuid, uuid)
  from public, anon, authenticated;
grant execute on function public.batata_expire_queue_mark_gc_terminal(uuid, uuid)
  to service_role;

-- ---------------------------------------------------------------------------
-- 2) Expire sweep: keep 935 Stripe evidence + run GC each pass
-- ---------------------------------------------------------------------------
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

      if nullif(trim(coalesce(r.stripe_payment_intent_id, '')), '') is null then
        update public.commerce_checkout_attempts a
        set stripe_payment_intent_id = s.pid,
            updated_at = timezone('utc', now())
        from (
          select trim(o.stripe_payment_intent_id) as pid
          from public.orders o
          where o.checkout_attempt_id = r.id
            and trim(coalesce(o.stripe_payment_intent_id, '')) like 'pi_%'
          order by o.updated_at desc nulls last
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

  -- Drain orphan queue rows that no longer need Stripe reconcile.
  v_gc := public.batata_expire_queue_gc_terminal_no_stripe(greatest(v_lim, 200));

  return jsonb_build_object(
    'ok', true,
    'scanned', v_n,
    'queued_for_stripe_reconcile', v_queued,
    'expired_direct_no_stripe', v_direct,
    'gc_terminal_no_stripe', coalesce((v_gc->>'gc_terminal_no_stripe')::int, 0)
  );
end;
$function$;

revoke all on function public.batata_expire_stale_commerce_checkouts(integer)
  from public, anon, authenticated;
grant execute on function public.batata_expire_stale_commerce_checkouts(integer)
  to service_role;

-- ---------------------------------------------------------------------------
-- 3) Invoke: GC first (works even if Vault/Edge HTTP broken), then Edge POST
--    Does NOT enable LIVE / does NOT change enabled flag.
-- ---------------------------------------------------------------------------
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
  v_open int := 0;
begin
  if not public.batata_is_cron_or_service_executor() then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  -- Always GC terminal no-Stripe orphans (SQL path; independent of Edge/Vault).
  begin
    v_gc := public.batata_expire_queue_gc_terminal_no_stripe(500);
  exception when others then
    v_gc := jsonb_build_object('ok', false, 'error', sqlerrm);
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
      'expire_queue_open', v_open
    );
  end if;

  -- Nothing left that needs Stripe Edge.
  if v_open = 0 then
    return jsonb_build_object(
      'ok', true,
      'skipped', true,
      'reason', 'queue_empty_after_gc',
      'gc', v_gc,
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
      'expire_queue_open', v_open,
      'hint', format(
        'Criar secrets Vault "%s" e "%s" (ou GUC temporário). Nunca JWT de utilizador.',
        v_cfg.vault_url_secret_name, v_cfg.vault_service_key_secret_name
      )
    );
  end if;

  -- Nunca usar chave publishable / anon.
  if v_key like 'eyJ%' then
    null;
  elsif v_key like 'sb_publishable%' or length(v_key) < 20 then
    return jsonb_build_object(
      'ok', false,
      'error', 'invalid_service_key_material',
      'gc', v_gc,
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
      'expire_queue_open', v_open,
      'hint', 'Activar pg_net ou Scheduled Edge Function nativa'
    );
  when others then
    return jsonb_build_object(
      'ok', false,
      'error', sqlerrm,
      'gc', v_gc,
      'expire_queue_open', v_open
    );
  end;

  return jsonb_build_object(
    'ok', true,
    'request_id', v_req_id,
    'gc', v_gc,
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

comment on function public.batata_invoke_reconcile_stale_checkouts() is
  'ZIP244: GC terminal no-Stripe queue first, then Vault HTTP to Edge. Does not enable LIVE.';

-- ---------------------------------------------------------------------------
-- 4) verify_cron: install OK ≠ efficacy — expose open_count / lag
-- ---------------------------------------------------------------------------
create or replace function public.batata_verify_cron_jobs()
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_ext boolean;
  v_expected text[] := array[
    'batata_expire_stale_commerce_checkouts',
    'reconcile_stale_checkouts',
    'reconcile_pending_payouts'
  ];
  v_name text;
  v_jobid bigint;
  v_matched text;
  v_install public.batata_cron_install_status%rowtype;
  v_items jsonb := '[]'::jsonb;
  v_all_ok boolean := true;
  v_detail text;
  v_open int := 0;
  v_lag int := null;
  v_efficacy boolean := true;
begin
  select exists (select 1 from pg_extension where extname = 'pg_cron') into v_ext;
  if not v_ext then
    return jsonb_build_object(
      'ok', false,
      'error', 'pg_cron_extension_missing',
      'jobs', '[]'::jsonb,
      'expire_queue', jsonb_build_object('open_count', null, 'lag_seconds', null, 'efficacy_ok', false)
    );
  end if;

  foreach v_name in array v_expected
  loop
    v_jobid := null;
    v_matched := null;
    v_detail := null;

    begin
      if v_name = 'reconcile_stale_checkouts' then
        select j.jobid, j.jobname into v_jobid, v_matched
        from cron.job j
        where j.jobname in (
          'reconcile_stale_checkouts',
          'batata_invoke_reconcile_stale_checkouts'
        )
        limit 1;
      elsif v_name = 'reconcile_pending_payouts' then
        select j.jobid, j.jobname into v_jobid, v_matched
        from cron.job j
        where j.jobname in (
          'reconcile_pending_payouts',
          'batata_invoke_reconcile_pending_payouts'
        )
        limit 1;
      else
        select j.jobid, j.jobname into v_jobid, v_matched
        from cron.job j
        where j.jobname = v_name
        limit 1;
      end if;
    exception when others then
      v_jobid := null;
      v_detail := sqlerrm;
    end;

    select * into v_install
    from public.batata_cron_install_status s
    where s.job_name in (v_name, coalesce(v_matched, v_name))
    order by case when s.job_name = v_name then 0 else 1 end
    limit 1;

    if v_jobid is null then
      v_all_ok := false;
      v_detail := coalesce(v_detail, 'job_not_in_cron_job');
      update public.batata_cron_install_status
      set verify_ok = false,
          verify_detail = v_detail,
          verified_at = timezone('utc', now()),
          updated_at = timezone('utc', now())
      where job_name = v_name;
      if not found then
        insert into public.batata_cron_install_status (
          job_name, desired_schedule, desired_command,
          install_ok, install_detail, verify_ok, verify_detail, verified_at
        ) values (
          v_name, '', '', false, 'never_installed', false, v_detail, timezone('utc', now())
        )
        on conflict do nothing;
      end if;
      v_items := v_items || jsonb_build_array(jsonb_build_object(
        'job_name', v_name,
        'ok', false,
        'cron_jobid', v_jobid,
        'matched_jobname', v_matched,
        'install_ok', coalesce(v_install.install_ok, false),
        'detail', v_detail
      ));
    else
      update public.batata_cron_install_status
      set verify_ok = true,
          verify_detail = 'present_in_cron_job',
          cron_jobid = v_jobid,
          verified_at = timezone('utc', now()),
          updated_at = timezone('utc', now())
      where job_name = coalesce(v_matched, v_name);
      if not found then
        insert into public.batata_cron_install_status (
          job_name, desired_schedule, desired_command,
          install_ok, install_detail, verify_ok, verify_detail, cron_jobid, verified_at
        ) values (
          coalesce(v_matched, v_name), '', '', true, 'alias_ok', true,
          'present_in_cron_job', v_jobid, timezone('utc', now())
        )
        on conflict (job_name) do update
          set verify_ok = true,
              verify_detail = 'present_in_cron_job',
              cron_jobid = excluded.cron_jobid,
              verified_at = timezone('utc', now()),
              updated_at = timezone('utc', now());
      end if;
      v_items := v_items || jsonb_build_array(jsonb_build_object(
        'job_name', v_name,
        'ok', true,
        'cron_jobid', v_jobid,
        'matched_jobname', v_matched,
        'install_ok', true
      ));
    end if;
  end loop;

  select count(*)::int into v_open
  from public.commerce_checkout_expire_queue
  where processed_at is null;

  if v_open > 0 then
    select greatest(
      0,
      floor(extract(epoch from (timezone('utc', now()) - min(q.enqueued_at))))::int
    )
    into v_lag
    from public.commerce_checkout_expire_queue q
    where q.processed_at is null;
  else
    v_lag := 0;
  end if;

  -- Claimable backlog older than 30 min ⇒ install≠eficácia (C8-243-N05).
  v_efficacy := (v_open = 0) or (coalesce(v_lag, 0) < 1800);

  return jsonb_build_object(
    'ok', v_all_ok,
    'efficacy_ok', v_efficacy and v_all_ok,
    'jobs', v_items,
    'expire_queue', jsonb_build_object(
      'open_count', v_open,
      'lag_seconds', v_lag,
      'efficacy_ok', v_efficacy
    )
  );
end;
$function$;

revoke all on function public.batata_verify_cron_jobs()
  from public, anon, authenticated;
grant execute on function public.batata_verify_cron_jobs()
  to service_role;

notify pgrst, 'reload schema';
