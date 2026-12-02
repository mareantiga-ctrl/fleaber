-- SUPERSEDED BY ZIP228 — ver tool/reports/228-fecho/APPLY_ORDER.md
-- ZIP227 — payout_pending_reconcile: marcar + listar + recovery sem duplo crédito.
-- PREPARADO; NÃO aplicar em PROD (STOP SEM GO).
-- Regras:
--   debited → pending_reconcile (sem mexer no saldo)
--   pending_reconcile + Transfer Stripe → finish (sem recredit)
--   pending_reconcile + rejeição definitiva verificada → fail (recredit UMA vez)
--   transferred / failed → idempotente; nunca segundo crédito

do $$
begin
  if to_regclass('public.wallet_payout_ledger') is null then
    return;
  end if;
  alter table public.wallet_payout_ledger
    drop constraint if exists wallet_payout_ledger_status_check;
  alter table public.wallet_payout_ledger
    add constraint wallet_payout_ledger_status_check
    check (status = any (array[
      'debited'::text,
      'pending_reconcile'::text,
      'transferred'::text,
      'failed'::text
    ]));
exception when others then
  raise notice 'payout status chk: %', sqlerrm;
end $$;

create or replace function public.batata_wallet_payout_mark_pending_reconcile(
  p_idempotency_key text,
  p_reason text default 'ambiguous_transfer'
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_role text := coalesce(auth.role(), '');
  v_key text := nullif(trim(coalesce(p_idempotency_key, '')), '');
  v_row public.wallet_payout_ledger%rowtype;
begin
  if v_role is distinct from 'service_role' then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if v_key is null then
    return jsonb_build_object('ok', false, 'error', 'missing_idempotency_key');
  end if;

  select * into v_row
  from public.wallet_payout_ledger
  where idempotency_key = v_key
  for update;

  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;

  if v_row.status = 'transferred' then
    return jsonb_build_object(
      'ok', true, 'idempotent', true, 'status', 'transferred',
      'stripe_transfer_id', v_row.stripe_transfer_id
    );
  end if;

  if v_row.status = 'failed' then
    return jsonb_build_object('ok', true, 'idempotent', true, 'status', 'failed');
  end if;

  if v_row.status = 'pending_reconcile' then
    update public.wallet_payout_ledger
    set reconcile_reason = coalesce(nullif(trim(p_reason), ''), reconcile_reason),
        reconcile_marked_at = coalesce(reconcile_marked_at, timezone('utc', now())),
        updated_at = now()
    where idempotency_key = v_key;
    return jsonb_build_object(
      'ok', true, 'idempotent', true, 'status', 'pending_reconcile'
    );
  end if;

  if v_row.status is distinct from 'debited' then
    return jsonb_build_object(
      'ok', false, 'error', 'invalid_status', 'status', v_row.status
    );
  end if;

  -- Sem alteração de saldo — só marca limbo para job de recovery.
  update public.wallet_payout_ledger
  set status = 'pending_reconcile',
      reconcile_reason = left(coalesce(nullif(trim(p_reason), ''), 'ambiguous_transfer'), 500),
      reconcile_marked_at = timezone('utc', now()),
      updated_at = now()
  where idempotency_key = v_key;

  return jsonb_build_object('ok', true, 'status', 'pending_reconcile');
end;
$function$;

revoke all on function public.batata_wallet_payout_mark_pending_reconcile(text, text)
  from public, anon, authenticated;
grant execute on function public.batata_wallet_payout_mark_pending_reconcile(text, text)
  to service_role;

create or replace function public.batata_wallet_payout_list_pending_reconcile(
  p_limit integer default 20
)
returns setof public.wallet_payout_ledger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_role text := coalesce(auth.role(), '');
  v_lim int := greatest(1, least(coalesce(p_limit, 20), 100));
begin
  if v_role is distinct from 'service_role' then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  return query
  select *
  from public.wallet_payout_ledger
  where status = 'pending_reconcile'
  order by coalesce(reconcile_marked_at, updated_at, created_at) asc nulls first
  limit v_lim;
end;
$function$;

revoke all on function public.batata_wallet_payout_list_pending_reconcile(integer)
  from public, anon, authenticated;
grant execute on function public.batata_wallet_payout_list_pending_reconcile(integer)
  to service_role;

-- Job config para Edge reconcile-pending-payouts (disabled por defeito).
insert into public.batata_edge_job_config (job_name, function_path, enabled)
values ('reconcile_pending_payouts', '/functions/v1/reconcile-pending-payouts', false)
on conflict (job_name) do nothing;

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
begin
  if not public.batata_is_cron_or_service_executor() then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  select * into v_cfg
  from public.batata_edge_job_config
  where job_name = 'reconcile_pending_payouts';

  if not found or not v_cfg.enabled then
    return jsonb_build_object('ok', false, 'error', 'job_disabled');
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
    return jsonb_build_object('ok', false, 'error', 'missing_vault_secrets');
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
        'job', 'reconcile_pending_payouts'
      )
    ) into v_req_id;
  exception when undefined_function then
    return jsonb_build_object('ok', false, 'error', 'pg_net_unavailable');
  when others then
    return jsonb_build_object('ok', false, 'error', sqlerrm);
  end;

  return jsonb_build_object('ok', true, 'request_id', v_req_id);
end;
$function$;

revoke all on function public.batata_invoke_reconcile_pending_payouts()
  from public, anon, authenticated;
grant execute on function public.batata_invoke_reconcile_pending_payouts()
  to service_role;
do $$
begin
  begin
    execute 'grant execute on function public.batata_invoke_reconcile_pending_payouts() to postgres';
  exception when others then null;
  end;
  begin
    execute 'grant execute on function public.batata_invoke_reconcile_pending_payouts() to supabase_admin';
  exception when others then null;
  end;
end $$;

do $cron_payout$
declare
  v_jobid bigint;
begin
  if not exists (select 1 from pg_extension where extname = 'pg_cron') then
    raise notice 'pg_cron ausente — skip payout reconcile schedule';
    return;
  end if;
  select j.jobid into v_jobid from cron.job j
  where j.jobname = 'batata_invoke_reconcile_pending_payouts' limit 1;
  if v_jobid is not null then
    perform cron.unschedule(v_jobid);
  end if;
  perform cron.schedule(
    'batata_invoke_reconcile_pending_payouts',
    '*/5 * * * *',
    $job$select public.batata_invoke_reconcile_pending_payouts();$job$
  );
exception when others then
  raise notice 'cron payout reconcile deferred: %', sqlerrm;
end;
$cron_payout$;

comment on function public.batata_wallet_payout_mark_pending_reconcile(text, text) is
  'ZIP227: debited→pending_reconcile sem recredit; recovery via Edge + finish.';

notify pgrst, 'reload schema';
