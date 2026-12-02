-- C1 Mission 259 — D17/D18/D19 remediation (smallest safe PROD patch)
-- 1) Fix cron invoke schema drift (job_key → job_name, vault_*_secret → *_name)
-- 2) Stock restore allowlist includes cancelado_reembolsado
-- 3) REVOKE direct authenticated EXECUTE on batata_request_account_deletion
-- 4) Checkout idempotency unique (nullable-safe)
-- 5) Harden orders table privileges (anon)

-- ---------------------------------------------------------------------------
-- F-258-01 — reconcile invokers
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
  where job_name = 'reconcile_stale_checkouts'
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
    where name = coalesce(
      nullif(trim(v_cfg.vault_url_secret_name), ''),
      'fleaber_supabase_url'
    )
    limit 1;
  exception when others then
    v_base := null;
  end;

  begin
    select decrypted_secret into v_key
    from vault.decrypted_secrets
    where name = coalesce(
      nullif(trim(v_cfg.vault_service_key_secret_name), ''),
      'fleaber_service_role_key'
    )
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

  v_url := rtrim(v_base, '/') || coalesce(
    nullif(trim(v_cfg.function_path), ''),
    '/functions/v1/reconcile-stale-checkouts'
  );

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
    'alert', coalesce(
      v_http->>'alert',
      case
        when v_open > 0
          and coalesce((v_http->>'ok')::boolean, false) is not true
        then 'reconcile_failed_with_open_queue'
        else null
      end
    )
  );
end;
$function$;

revoke all on function public.batata_invoke_reconcile_stale_checkouts()
  from public, anon, authenticated;
grant execute on function public.batata_invoke_reconcile_stale_checkouts()
  to service_role;
do $$ begin
  execute 'grant execute on function public.batata_invoke_reconcile_stale_checkouts() to postgres';
exception when others then null;
end $$;
do $$ begin
  execute 'grant execute on function public.batata_invoke_reconcile_stale_checkouts() to supabase_admin';
exception when others then null;
end $$;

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
  where job_name = 'reconcile_pending_payouts'
  limit 1;

  if not found or coalesce(v_cfg.enabled, false) is not true then
    return jsonb_build_object('ok', false, 'error', 'job_disabled_or_missing');
  end if;

  begin
    select decrypted_secret into v_base
    from vault.decrypted_secrets
    where name = coalesce(
      nullif(trim(v_cfg.vault_url_secret_name), ''),
      'fleaber_supabase_url'
    )
    limit 1;
  exception when others then
    v_base := null;
  end;

  begin
    select decrypted_secret into v_key
    from vault.decrypted_secrets
    where name = coalesce(
      nullif(trim(v_cfg.vault_service_key_secret_name), ''),
      'fleaber_service_role_key'
    )
    limit 1;
  exception when others then
    v_key := null;
  end;

  if nullif(trim(coalesce(v_base, '')), '') is null
     or nullif(trim(coalesce(v_key, '')), '') is null then
    return jsonb_build_object(
      'ok', false,
      'error', 'vault_missing',
      'alert', 'vault_missing_for_payout_reconcile'
    );
  end if;

  v_url := rtrim(v_base, '/') || coalesce(
    nullif(trim(v_cfg.function_path), ''),
    '/functions/v1/reconcile-pending-payouts'
  );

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

revoke all on function public.batata_invoke_reconcile_pending_payouts()
  from public, anon, authenticated;
grant execute on function public.batata_invoke_reconcile_pending_payouts()
  to service_role;
do $$ begin
  execute 'grant execute on function public.batata_invoke_reconcile_pending_payouts() to postgres';
exception when others then null;
end $$;
do $$ begin
  execute 'grant execute on function public.batata_invoke_reconcile_pending_payouts() to supabase_admin';
exception when others then null;
end $$;

-- ---------------------------------------------------------------------------
-- F-258-02 — refund stock restore for cancelado_reembolsado
-- ---------------------------------------------------------------------------
create or replace function public.batata_restore_stock_on_stripe_refund()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_units int;
  v_cleared int;
begin
  if TG_OP <> 'UPDATE' then
    return NEW;
  end if;
  if coalesce(nullif(trim(coalesce(NEW.stripe_refund_id, '')), ''), '') = '' then
    return NEW;
  end if;
  if coalesce(nullif(trim(coalesce(OLD.stripe_refund_id, '')), ''), '') <> '' then
    return NEW;
  end if;
  if NEW.product_id is null then
    return NEW;
  end if;
  if lower(trim(coalesce(NEW.status, ''))) not in (
    'devolvida',
    'cancelado',
    'cancelled',
    'canceled',
    'cancelado_reembolsado'
  ) then
    return NEW;
  end if;
  v_units := NEW.stock_units_applied;
  if v_units is null or v_units <= 0 then
    return NEW;
  end if;

  perform set_config('batata.allow_internal_order_cols', '1', true);

  update public.orders
     set stock_units_applied = null
   where id = NEW.id
     and stock_units_applied is not null;
  get diagnostics v_cleared = row_count;
  if v_cleared = 0 then
    return NEW;
  end if;
  update public.products
     set quantity = coalesce(quantity, 0) + v_units,
         is_sold = false,
         list_on_marketplace = true
   where id = NEW.product_id;
  return NEW;
end;
$function$;

revoke all on function public.batata_restore_stock_on_stripe_refund()
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- D18-F001 — Edge-only account deletion RPC
-- ---------------------------------------------------------------------------
revoke all on function public.batata_request_account_deletion(text)
  from public, anon, authenticated;
grant execute on function public.batata_request_account_deletion(text)
  to service_role;

comment on function public.batata_request_account_deletion(text) is
  'Mission 259: service_role / Edge only. App must call request-account-deletion Edge (confirm phrase + Auth ban).';

-- ---------------------------------------------------------------------------
-- F-258-05 — idempotency uniqueness (skip if duplicates already exist)
-- ---------------------------------------------------------------------------
do $$
declare
  v_dup int;
begin
  select count(*)::int into v_dup
  from (
    select client_idempotency_key
    from public.commerce_checkout_attempts
    where nullif(trim(client_idempotency_key), '') is not null
    group by client_idempotency_key
    having count(*) > 1
  ) d;

  if v_dup = 0 then
    execute $idx$
      create unique index if not exists commerce_checkout_attempts_client_idem_uidx
        on public.commerce_checkout_attempts (client_idempotency_key)
        where nullif(trim(client_idempotency_key), '') is not null
    $idx$;
  else
    raise notice 'skip unique idem index: % duplicate keys present', v_dup;
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- F-258-06 — harden orders privileges (RLS remains source of truth)
-- ---------------------------------------------------------------------------
revoke insert, update, delete on table public.orders from anon;
-- authenticated keeps privileges only if needed for RLS party policies; tighten delete
revoke delete on table public.orders from authenticated;

notify pgrst, 'reload schema';
