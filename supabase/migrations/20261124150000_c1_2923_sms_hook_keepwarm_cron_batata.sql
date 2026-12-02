-- C1 292.3 — Keep-warm do Edge send-sms-bulkgate (Auth SMS hard timeout ~5s).
-- Não envia SMS; só GET /warm para evitar cold start após inatividade.
-- BATATA: não toca Stripe LIVE / DPD comercial / password policy.

create or replace function public.batata_invoke_sms_hook_keepwarm()
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'net', 'extensions', 'vault'
as $function$
declare
  v_base text;
  v_key text;
  v_url text;
  v_req_id bigint;
begin
  if not public.batata_is_cron_or_service_executor() then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  begin
    select decrypted_secret into v_base
    from vault.decrypted_secrets
    where name = 'fleaber_supabase_url'
    limit 1;
  exception when others then
    v_base := null;
  end;

  begin
    select decrypted_secret into v_key
    from vault.decrypted_secrets
    where name = 'fleaber_service_role_key'
    limit 1;
  exception when others then
    v_key := null;
  end;

  if nullif(trim(coalesce(v_base, '')), '') is null
     or nullif(trim(coalesce(v_key, '')), '') is null then
    return jsonb_build_object('ok', false, 'error', 'vault_missing');
  end if;

  v_url := rtrim(v_base, '/') || '/functions/v1/send-sms-bulkgate/warm';

  begin
    select net.http_get(
      url := v_url,
      headers := jsonb_build_object(
        'Authorization', 'Bearer ' || v_key,
        'apikey', v_key
      ),
      timeout_milliseconds := 8000
    ) into v_req_id;
  exception when others then
    -- Fallback POST se http_get indisponível nesta versão pg_net
    begin
      select net.http_post(
        url := v_url,
        body := '{}'::jsonb,
        params := '{}'::jsonb,
        headers := jsonb_build_object(
          'Content-Type', 'application/json',
          'Authorization', 'Bearer ' || v_key,
          'apikey', v_key
        ),
        timeout_milliseconds := 8000
      ) into v_req_id;
    exception when others then
      return jsonb_build_object(
        'ok', false,
        'error', 'pg_net_unavailable',
        'detail', sqlerrm
      );
    end;
  end;

  return jsonb_build_object(
    'ok', true,
    'request_id', v_req_id,
    'url_path', '/functions/v1/send-sms-bulkgate/warm'
  );
end;
$function$;

revoke all on function public.batata_invoke_sms_hook_keepwarm()
  from public, anon, authenticated;
grant execute on function public.batata_invoke_sms_hook_keepwarm()
  to service_role;
do $$ begin
  execute 'grant execute on function public.batata_invoke_sms_hook_keepwarm() to postgres';
exception when others then null;
end $$;
do $$ begin
  execute 'grant execute on function public.batata_invoke_sms_hook_keepwarm() to supabase_admin';
exception when others then null;
end $$;

-- A cada 3 minutos (isolate Edge esfria em poucos minutos).
do $$
begin
  if exists (select 1 from cron.job where jobname = 'batata_sms_hook_keepwarm') then
    perform cron.unschedule('batata_sms_hook_keepwarm');
  end if;
  perform cron.schedule(
    'batata_sms_hook_keepwarm',
    '*/3 * * * *',
    $cron$select public.batata_invoke_sms_hook_keepwarm();$cron$
  );
exception
  when undefined_table then
    raise notice 'cron.job missing — sms keepwarm schedule skipped';
  when others then
    raise notice 'sms keepwarm cron schedule: %', SQLERRM;
end $$;

comment on function public.batata_invoke_sms_hook_keepwarm() is
  'C1 292.3: ping GET send-sms-bulkgate/warm — evita hook_timeout Auth após idle.';
