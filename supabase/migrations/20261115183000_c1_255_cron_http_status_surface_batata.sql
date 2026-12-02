-- C1 Mission 255 — surface Edge HTTP status from pg_net so cron is not false-green.
-- After net.http_post, wait briefly for net._http_response and return status_code.
-- Does not change auth; observability only (+ raise alert flag in jsonb).

create or replace function public.batata_pgnet_await_status(
  p_request_id bigint,
  p_timeout_ms int default 8000
)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'net'
as $function$
declare
  v_deadline timestamptz := clock_timestamp() + make_interval(secs => greatest(1, least(coalesce(p_timeout_ms, 8000), 15000)) / 1000.0);
  v_status int;
  v_err text;
  v_timed_out boolean;
  v_prefix text;
begin
  if p_request_id is null then
    return jsonb_build_object('ok', false, 'error', 'missing_request_id');
  end if;

  loop
    select r.status_code, r.error_msg, r.timed_out,
           left(coalesce(r.content, ''), 120)
      into v_status, v_err, v_timed_out, v_prefix
    from net._http_response r
    where r.id = p_request_id;

    if found and (v_status is not null or coalesce(v_timed_out, false) or v_err is not null) then
      return jsonb_build_object(
        'ok', (v_status is not null and v_status >= 200 and v_status < 300),
        'request_id', p_request_id,
        'status_code', v_status,
        'timed_out', coalesce(v_timed_out, false),
        'error_msg', v_err,
        'content_prefix', v_prefix,
        'alert', case
          when v_status = 401 then 'edge_http_401_forbidden'
          when v_status is null then 'edge_http_no_status'
          when v_status < 200 or v_status >= 300 then 'edge_http_non_2xx'
          else null
        end
      );
    end if;

    exit when clock_timestamp() >= v_deadline;
    perform pg_sleep(0.25);
  end loop;

  return jsonb_build_object(
    'ok', false,
    'request_id', p_request_id,
    'error', 'await_timeout',
    'alert', 'edge_http_await_timeout'
  );
end;
$function$;

revoke all on function public.batata_pgnet_await_status(bigint, int) from public, anon, authenticated;
grant execute on function public.batata_pgnet_await_status(bigint, int) to service_role;

-- Patch stale-checkout invoke to include await status (keep existing GC + post).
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
  v_http jsonb;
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
  where job_key = 'reconcile_stale_checkouts'
  limit 1;

  if not found or coalesce(v_cfg.enabled, false) is not true then
    return jsonb_build_object(
      'ok', false,
      'error', 'job_disabled_or_missing',
      'open_queue', v_open,
      'gc', v_gc,
      'gc_pago', v_gc_pago
    );
  end if;

  begin
    select decrypted_secret into v_base
    from vault.decrypted_secrets
    where name = coalesce(nullif(trim(v_cfg.vault_url_secret), ''), 'fleaber_supabase_url')
    limit 1;
  exception when others then
    v_base := null;
  end;

  begin
    select decrypted_secret into v_key
    from vault.decrypted_secrets
    where name = coalesce(nullif(trim(v_cfg.vault_key_secret), ''), 'fleaber_service_role_key')
    limit 1;
  exception when others then
    v_key := null;
  end;

  if nullif(trim(coalesce(v_base, '')), '') is null
     or nullif(trim(coalesce(v_key, '')), '') is null then
    return jsonb_build_object(
      'ok', false,
      'error', 'vault_missing',
      'open_queue', v_open,
      'gc', v_gc,
      'gc_pago', v_gc_pago,
      'alert', 'vault_missing_for_reconcile'
    );
  end if;

  v_url := rtrim(v_base, '/') || '/functions/v1/reconcile-stale-checkouts';

  select net.http_post(
    url := v_url,
    body := '{}'::jsonb,
    params := '{}'::jsonb,
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer ' || v_key
    ),
    timeout_milliseconds := 25000
  ) into v_req_id;

  v_http := public.batata_pgnet_await_status(v_req_id, 8000);

  return jsonb_build_object(
    'ok', coalesce((v_http->>'ok')::boolean, false),
    'request_id', v_req_id,
    'http', v_http,
    'open_queue', v_open,
    'gc', v_gc,
    'gc_pago', v_gc_pago,
    'alert', coalesce(v_http->>'alert', case when v_open > 0 and coalesce((v_http->>'ok')::boolean, false) is not true then 'reconcile_failed_with_open_queue' else null end)
  );
end;
$function$;

revoke all on function public.batata_invoke_reconcile_stale_checkouts() from public, anon, authenticated;
grant execute on function public.batata_invoke_reconcile_stale_checkouts() to service_role;
do $$ begin
  execute 'grant execute on function public.batata_invoke_reconcile_stale_checkouts() to postgres';
exception when others then null;
end $$;
do $$ begin
  execute 'grant execute on function public.batata_invoke_reconcile_stale_checkouts() to supabase_admin';
exception when others then null;
end $$;

-- Mirror for payouts
create or replace function public.batata_invoke_reconcile_pending_payouts()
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
  v_http jsonb;
begin
  if not public.batata_is_cron_or_service_executor() then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  select * into v_cfg
  from public.batata_edge_job_config
  where job_key = 'reconcile_pending_payouts'
  limit 1;

  if not found or coalesce(v_cfg.enabled, false) is not true then
    return jsonb_build_object('ok', false, 'error', 'job_disabled_or_missing');
  end if;

  begin
    select decrypted_secret into v_base
    from vault.decrypted_secrets
    where name = coalesce(nullif(trim(v_cfg.vault_url_secret), ''), 'fleaber_supabase_url')
    limit 1;
  exception when others then
    v_base := null;
  end;

  begin
    select decrypted_secret into v_key
    from vault.decrypted_secrets
    where name = coalesce(nullif(trim(v_cfg.vault_key_secret), ''), 'fleaber_service_role_key')
    limit 1;
  exception when others then
    v_key := null;
  end;

  if nullif(trim(coalesce(v_base, '')), '') is null
     or nullif(trim(coalesce(v_key, '')), '') is null then
    return jsonb_build_object('ok', false, 'error', 'vault_missing', 'alert', 'vault_missing_for_payout_reconcile');
  end if;

  v_url := rtrim(v_base, '/') || '/functions/v1/reconcile-pending-payouts';

  select net.http_post(
    url := v_url,
    body := '{}'::jsonb,
    params := '{}'::jsonb,
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer ' || v_key
    ),
    timeout_milliseconds := 25000
  ) into v_req_id;

  v_http := public.batata_pgnet_await_status(v_req_id, 8000);

  return jsonb_build_object(
    'ok', coalesce((v_http->>'ok')::boolean, false),
    'request_id', v_req_id,
    'http', v_http,
    'alert', v_http->>'alert'
  );
end;
$function$;

revoke all on function public.batata_invoke_reconcile_pending_payouts() from public, anon, authenticated;
grant execute on function public.batata_invoke_reconcile_pending_payouts() to service_role;
do $$ begin
  execute 'grant execute on function public.batata_invoke_reconcile_pending_payouts() to postgres';
exception when others then null;
end $$;
do $$ begin
  execute 'grant execute on function public.batata_invoke_reconcile_pending_payouts() to supabase_admin';
exception when others then null;
end $$;

notify pgrst, 'reload schema';
