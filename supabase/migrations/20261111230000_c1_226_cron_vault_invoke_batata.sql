-- SUPERSEDED BY ZIP228 — ver tool/reports/228-fecho/APPLY_ORDER.md
-- ZIP226 — cron invoke sem JWT PostgREST; credenciais via Vault.
-- PREPARADO; NÃO aplicar em PROD sem autorização.
-- Cadeia consolidada 226 (supersede 225/224 cron). Conteúdo funcional = 225 + header.

create table if not exists public.batata_edge_job_config (
  job_name text primary key,
  function_path text not null,
  enabled boolean not null default false,
  schedule_cron text not null default '*/5 * * * *',
  vault_url_secret_name text not null default 'fleaber_supabase_url',
  vault_service_key_secret_name text not null default 'fleaber_service_role_key',
  updated_at timestamptz not null default timezone('utc', now()),
  constraint batata_edge_job_config_path_chk
    check (function_path ~ '^/functions/v1/[a-z0-9\-]+$')
);

alter table public.batata_edge_job_config
  add column if not exists vault_url_secret_name text not null default 'fleaber_supabase_url';
alter table public.batata_edge_job_config
  add column if not exists vault_service_key_secret_name text not null default 'fleaber_service_role_key';

insert into public.batata_edge_job_config (job_name, function_path, enabled)
values ('reconcile_stale_checkouts', '/functions/v1/reconcile-stale-checkouts', false)
on conflict (job_name) do nothing;

revoke all on table public.batata_edge_job_config from public, anon, authenticated;
grant select on table public.batata_edge_job_config to service_role;
grant update (enabled, schedule_cron, vault_url_secret_name, vault_service_key_secret_name, updated_at)
  on table public.batata_edge_job_config to service_role;

alter table public.batata_edge_job_config enable row level security;

-- Quem pode invocar o job (cron DB roles) — NÃO anon/authenticated.
create or replace function public.batata_is_cron_or_service_executor()
returns boolean
language plpgsql
stable
security definer
set search_path to 'public'
as $function$
declare
  v_session text := lower(coalesce(session_user, ''));
  v_current text := lower(coalesce(current_user, ''));
  v_role text := lower(trim(coalesce(auth.role(), '')));
begin
  -- Pedidos com JWT de cliente → sempre negado (mesmo sob postgres).
  if v_role in ('anon', 'authenticated') then
    return false;
  end if;
  -- JWT service_role (Edge / Dashboard) OK.
  if v_role = 'service_role' then
    return true;
  end if;
  -- Sem JWT (pg_cron): session_user do owner do job.
  if v_role = '' then
    if v_session in ('postgres', 'supabase_admin', 'supabase_cron', 'pg_cron')
       or v_current in ('postgres', 'supabase_admin', 'supabase_cron')
    then
      return true;
    end if;
  end if;
  return false;
end;
$function$;

revoke all on function public.batata_is_cron_or_service_executor()
  from public, anon, authenticated;
grant execute on function public.batata_is_cron_or_service_executor()
  to service_role;

-- Lê segredo do Vault (preferido) com fallback GUC não-commitado.
create or replace function public.batata_vault_secret(p_name text)
returns text
language plpgsql
stable
security definer
set search_path to 'public', 'vault'
as $function$
declare
  v_name text := nullif(trim(coalesce(p_name, '')), '');
  v_val text;
begin
  if v_name is null then
    return null;
  end if;
  if not public.batata_is_cron_or_service_executor() then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if to_regclass('vault.decrypted_secrets') is not null then
    begin
      execute $q$
        select nullif(trim(decrypted_secret), '')
        from vault.decrypted_secrets
        where name = $1
        limit 1
      $q$ into v_val using v_name;
      if v_val is not null then
        return v_val;
      end if;
    exception when others then
      -- vault pode existir sem permissões nesta sessão
      null;
    end;
  end if;

  -- Fallback ops: GUC (nunca em migrations commitadas com valores).
  v_val := nullif(trim(coalesce(
    current_setting('app.settings.' || replace(v_name, 'fleaber_', ''), true),
    ''
  )), '');
  return v_val;
end;
$function$;

revoke all on function public.batata_vault_secret(text)
  from public, anon, authenticated;
-- Execução só via funções SECURITY DEFINER (cron/service). Sem GRANT amplo.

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
begin
  if not public.batata_is_cron_or_service_executor() then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  select * into v_cfg
  from public.batata_edge_job_config
  where job_name = 'reconcile_stale_checkouts';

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
    return jsonb_build_object(
      'ok', false,
      'error', 'missing_vault_secrets',
      'hint', format(
        'Criar secrets Vault "%s" e "%s" (ou GUC temporário). Nunca JWT de utilizador.',
        v_cfg.vault_url_secret_name, v_cfg.vault_service_key_secret_name
      )
    );
  end if;

  -- Nunca usar chave publishable / anon.
  if v_key like 'eyJ%' then
    -- JWT service_role é esperado; ok
    null;
  elsif v_key like 'sb_publishable%' or length(v_key) < 20 then
    return jsonb_build_object('ok', false, 'error', 'invalid_service_key_material');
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
      'hint', 'Activar pg_net ou Scheduled Edge Function nativa'
    );
  when others then
    return jsonb_build_object('ok', false, 'error', sqlerrm);
  end;

  return jsonb_build_object('ok', true, 'request_id', v_req_id);
end;
$function$;

revoke all on function public.batata_invoke_reconcile_stale_checkouts()
  from public, anon, authenticated;
-- GRANT só a papéis de sistema (cron corre como postgres/supabase_admin).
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

do $cron_edge$
declare
  v_jobid bigint;
begin
  if not exists (select 1 from pg_extension where extname = 'pg_cron') then
    raise notice 'pg_cron ausente — skip';
    return;
  end if;
  select j.jobid into v_jobid from cron.job j
  where j.jobname = 'batata_invoke_reconcile_stale_checkouts' limit 1;
  if v_jobid is not null then
    perform cron.unschedule(v_jobid);
  end if;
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
  'ZIP225: cron/postgres/supabase_admin OU service_role; secrets Vault; sem JWT utilizador.';

notify pgrst, 'reload schema';
