-- SUPERSEDED BY ZIP228 — ver tool/reports/228-fecho/APPLY_ORDER.md
-- ZIP224 — agendamento Edge reconcile (pg_net) + sem redefinir funções 223/222.
-- PREPARADO; NÃO aplicar em PROD sem autorização.
-- Segredo NÃO fica em SQL: usar Vault / Dashboard secrets + URL da function.

create table if not exists public.batata_edge_job_config (
  job_name text primary key,
  function_path text not null,
  enabled boolean not null default false,
  schedule_cron text not null default '*/5 * * * *',
  updated_at timestamptz not null default timezone('utc', now()),
  constraint batata_edge_job_config_path_chk
    check (function_path ~ '^/functions/v1/[a-z0-9\-]+$')
);

insert into public.batata_edge_job_config (job_name, function_path, enabled)
values ('reconcile_stale_checkouts', '/functions/v1/reconcile-stale-checkouts', false)
on conflict (job_name) do nothing;

revoke all on table public.batata_edge_job_config from public, anon, authenticated;
grant select on table public.batata_edge_job_config to service_role;
-- enable só via service_role update (ops)
grant update (enabled, schedule_cron, updated_at) on table public.batata_edge_job_config to service_role;

alter table public.batata_edge_job_config enable row level security;

-- Invoca Edge com Bearer service_role (current_setting request). Só service_role.
create or replace function public.batata_invoke_reconcile_stale_checkouts()
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'net', 'extensions'
as $function$
declare
  v_role text := coalesce(auth.role(), '');
  v_cfg public.batata_edge_job_config%rowtype;
  v_base text;
  v_key text;
  v_url text;
  v_req_id bigint;
begin
  if v_role is distinct from 'service_role' then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  select * into v_cfg
  from public.batata_edge_job_config
  where job_name = 'reconcile_stale_checkouts';

  if not found or not v_cfg.enabled then
    return jsonb_build_object('ok', false, 'error', 'job_disabled');
  end if;

  -- Preferir GUCs definidos no Dashboard (não commitados).
  v_base := nullif(trim(coalesce(
    current_setting('app.settings.supabase_url', true),
    current_setting('supabase.url', true),
    ''
  )), '');
  v_key := nullif(trim(coalesce(
    current_setting('app.settings.service_role_key', true),
    ''
  )), '');

  if v_base is null or v_key is null then
    return jsonb_build_object(
      'ok', false,
      'error', 'missing_app_settings',
      'hint', 'Definir app.settings.supabase_url e app.settings.service_role_key antes de enable'
    );
  end if;

  v_url := rtrim(v_base, '/') || v_cfg.function_path;

  if to_regprocedure('net.http_post(jsonb)') is null
     and to_regprocedure(
       'net.http_post(url := text, body := jsonb, params := jsonb, headers := jsonb, timeout_milliseconds := integer)'
     ) is null
  then
    -- Fallback: só regista intenção (sem extensão).
    return jsonb_build_object(
      'ok', false,
      'error', 'pg_net_unavailable',
      'url', v_url,
      'hint', 'Activar extensão pg_net ou invocar Edge via Supabase Scheduled Functions'
    );
  end if;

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
  exception when others then
    return jsonb_build_object('ok', false, 'error', sqlerrm);
  end;

  return jsonb_build_object('ok', true, 'request_id', v_req_id, 'url', v_url);
end;
$function$;

revoke all on function public.batata_invoke_reconcile_stale_checkouts()
  from public, anon, authenticated;
grant execute on function public.batata_invoke_reconcile_stale_checkouts()
  to service_role;

do $cron_edge$
declare
  v_jobid bigint;
begin
  if not exists (select 1 from pg_extension where extname = 'pg_cron') then
    raise notice 'pg_cron ausente — skip edge schedule';
    return;
  end if;

  select j.jobid into v_jobid from cron.job j
  where j.jobname = 'batata_invoke_reconcile_stale_checkouts' limit 1;
  if v_jobid is not null then
    perform cron.unschedule(v_jobid);
  end if;

  -- Schedule existe mas job_config.enabled=false por defeito → no-op seguro.
  perform cron.schedule(
    'batata_invoke_reconcile_stale_checkouts',
    '*/5 * * * *',
    $job$select public.batata_invoke_reconcile_stale_checkouts();$job$
  );
exception when others then
  raise notice 'cron edge deferred: %', sqlerrm;
end;
$cron_edge$;

comment on function public.batata_invoke_reconcile_stale_checkouts() is
  'ZIP224: invoca Edge reconcile-stale-checkouts com Bearer service_role; disabled até enable+app.settings.';

notify pgrst, 'reload schema';
