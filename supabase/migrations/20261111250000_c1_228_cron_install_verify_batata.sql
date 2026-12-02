-- ZIP228 — cron: instalação explícita; falha ≠ sucesso.
-- PREPARADO; NÃO aplicar em PROD (STOP SEM GO).
-- Preserva jobs 227; adiciona ledger de instalação + verificação.

create table if not exists public.batata_cron_install_status (
  job_name text primary key,
  desired_schedule text not null,
  desired_command text not null,
  install_ok boolean not null default false,
  install_detail text null,
  cron_jobid bigint null,
  verified_at timestamptz null,
  verify_ok boolean null,
  verify_detail text null,
  updated_at timestamptz not null default timezone('utc', now())
);

revoke all on table public.batata_cron_install_status from public, anon, authenticated;
grant select, insert, update on table public.batata_cron_install_status to service_role;
alter table public.batata_cron_install_status enable row level security;

drop policy if exists batata_cron_install_status_service on public.batata_cron_install_status;
create policy batata_cron_install_status_service
  on public.batata_cron_install_status
  for all to service_role
  using (true) with check (true);

create or replace function public.batata_cron_try_schedule(
  p_job_name text,
  p_schedule text,
  p_command text
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_jobid bigint;
  v_ext boolean;
begin
  -- Bloquear JWT de cliente; permitir service_role, cron executor, ou sessão sem JWT (migration).
  if coalesce(auth.role(), '') in ('anon', 'authenticated') then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if coalesce(auth.role(), '') is distinct from 'service_role'
     and coalesce(auth.role(), '') <> ''
     and not public.batata_is_cron_or_service_executor()
  then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  select exists (select 1 from pg_extension where extname = 'pg_cron')
    into v_ext;

  if not v_ext then
    insert into public.batata_cron_install_status as s (
      job_name, desired_schedule, desired_command,
      install_ok, install_detail, cron_jobid, updated_at
    ) values (
      p_job_name, p_schedule, p_command,
      false, 'pg_cron_extension_missing', null, timezone('utc', now())
    )
    on conflict (job_name) do update set
      desired_schedule = excluded.desired_schedule,
      desired_command = excluded.desired_command,
      install_ok = false,
      install_detail = 'pg_cron_extension_missing',
      cron_jobid = null,
      updated_at = timezone('utc', now());
    return jsonb_build_object(
      'ok', false,
      'error', 'pg_cron_extension_missing',
      'job_name', p_job_name
    );
  end if;

  begin
    select j.jobid into v_jobid from cron.job j
    where j.jobname = p_job_name limit 1;
    if v_jobid is not null then
      perform cron.unschedule(v_jobid);
    end if;
    perform cron.schedule(p_job_name, p_schedule, p_command);
    select j.jobid into v_jobid from cron.job j
    where j.jobname = p_job_name limit 1;

    if v_jobid is null then
      insert into public.batata_cron_install_status as s (
        job_name, desired_schedule, desired_command,
        install_ok, install_detail, cron_jobid, updated_at
      ) values (
        p_job_name, p_schedule, p_command,
        false, 'schedule_returned_but_job_not_found', null, timezone('utc', now())
      )
      on conflict (job_name) do update set
        install_ok = false,
        install_detail = 'schedule_returned_but_job_not_found',
        cron_jobid = null,
        updated_at = timezone('utc', now());
      return jsonb_build_object(
        'ok', false,
        'error', 'schedule_returned_but_job_not_found',
        'job_name', p_job_name
      );
    end if;

    insert into public.batata_cron_install_status as s (
      job_name, desired_schedule, desired_command,
      install_ok, install_detail, cron_jobid, updated_at
    ) values (
      p_job_name, p_schedule, p_command,
      true, 'scheduled', v_jobid, timezone('utc', now())
    )
    on conflict (job_name) do update set
      desired_schedule = excluded.desired_schedule,
      desired_command = excluded.desired_command,
      install_ok = true,
      install_detail = 'scheduled',
      cron_jobid = excluded.cron_jobid,
      updated_at = timezone('utc', now());

    return jsonb_build_object(
      'ok', true, 'job_name', p_job_name, 'jobid', v_jobid
    );
  exception when others then
    insert into public.batata_cron_install_status as s (
      job_name, desired_schedule, desired_command,
      install_ok, install_detail, cron_jobid, updated_at
    ) values (
      p_job_name, p_schedule, p_command,
      false, left(sqlerrm, 1000), null, timezone('utc', now())
    )
    on conflict (job_name) do update set
      install_ok = false,
      install_detail = left(sqlerrm, 1000),
      cron_jobid = null,
      updated_at = timezone('utc', now());
    return jsonb_build_object(
      'ok', false,
      'error', sqlerrm,
      'job_name', p_job_name
    );
  end;
end;
$function$;

revoke all on function public.batata_cron_try_schedule(text, text, text)
  from public, anon, authenticated;
grant execute on function public.batata_cron_try_schedule(text, text, text)
  to service_role;

-- Verificação explícita: nunca reporta sucesso se job em falta / install_ok=false.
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
    'batata_invoke_reconcile_stale_checkouts',
    'batata_invoke_reconcile_pending_payouts'
  ];
  v_name text;
  v_jobid bigint;
  v_install public.batata_cron_install_status%rowtype;
  v_items jsonb := '[]'::jsonb;
  v_all_ok boolean := true;
  v_detail text;
begin
  select exists (select 1 from pg_extension where extname = 'pg_cron') into v_ext;
  if not v_ext then
    return jsonb_build_object(
      'ok', false,
      'error', 'pg_cron_extension_missing',
      'jobs', '[]'::jsonb
    );
  end if;

  foreach v_name in array v_expected
  loop
    v_jobid := null;
    v_detail := null;
    begin
      select j.jobid into v_jobid from cron.job j where j.jobname = v_name limit 1;
    exception when others then
      v_jobid := null;
      v_detail := sqlerrm;
    end;

    select * into v_install
    from public.batata_cron_install_status s
    where s.job_name = v_name;

    if v_jobid is null or coalesce(v_install.install_ok, false) is not true then
      v_all_ok := false;
      v_detail := coalesce(
        v_detail,
        case when v_jobid is null then 'job_not_in_cron_job'
             when not coalesce(v_install.install_ok, false) then coalesce(v_install.install_detail, 'install_not_ok')
             else 'unknown'
        end
      );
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
      where job_name = v_name;
      v_items := v_items || jsonb_build_array(jsonb_build_object(
        'job_name', v_name,
        'ok', true,
        'cron_jobid', v_jobid,
        'install_ok', true
      ));
    end if;
  end loop;

  return jsonb_build_object('ok', v_all_ok, 'jobs', v_items);
end;
$function$;

revoke all on function public.batata_verify_cron_jobs()
  from public, anon, authenticated;
grant execute on function public.batata_verify_cron_jobs()
  to service_role;

-- Re-instalar jobs 227 via helper (resultado registado; falha ≠ ok).
do $reinstall$
declare
  r jsonb;
begin
  r := public.batata_cron_try_schedule(
    'batata_expire_stale_commerce_checkouts',
    '*/10 * * * *',
    $job$select public.batata_expire_stale_commerce_checkouts(100);$job$
  );
  raise notice 'cron expire install: %', r;

  r := public.batata_cron_try_schedule(
    'batata_invoke_reconcile_stale_checkouts',
    '*/5 * * * *',
    $job$select public.batata_invoke_reconcile_stale_checkouts();$job$
  );
  raise notice 'cron checkout reconcile install: %', r;

  r := public.batata_cron_try_schedule(
    'batata_invoke_reconcile_pending_payouts',
    '*/5 * * * *',
    $job$select public.batata_invoke_reconcile_pending_payouts();$job$
  );
  raise notice 'cron payout reconcile install: %', r;
exception when others then
  -- Migration não deve fingir sucesso silencioso: regista erro global.
  insert into public.batata_cron_install_status (
    job_name, desired_schedule, desired_command,
    install_ok, install_detail, updated_at
  ) values (
    '_batch_reinstall', '', '', false, left(sqlerrm, 1000), timezone('utc', now())
  )
  on conflict (job_name) do update set
    install_ok = false,
    install_detail = left(sqlerrm, 1000),
    updated_at = timezone('utc', now());
  raise notice 'cron reinstall batch error (recorded, not success): %', sqlerrm;
end;
$reinstall$;

notify pgrst, 'reload schema';
