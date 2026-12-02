-- C1 ZIP 242 / F-239-05
-- verify_cron expected batata_invoke_* but PROD cron.job uses reconcile_stale_checkouts / reconcile_pending_payouts.

create or replace function public.batata_verify_cron_jobs()
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_ext boolean;
  -- logical name → acceptable cron.job.jobname aliases
  v_expected text[] := array[
    'batata_expire_stale_commerce_checkouts',
    'reconcile_stale_checkouts',
    'reconcile_pending_payouts'
  ];
  v_aliases text[][];
  v_name text;
  v_alias text;
  v_jobid bigint;
  v_matched text;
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
    v_matched := null;
    v_detail := null;

    -- Accept legacy batata_invoke_* names as aliases for reconcile_* rows.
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

  return jsonb_build_object('ok', v_all_ok, 'jobs', v_items);
end;
$function$;

revoke all on function public.batata_verify_cron_jobs()
  from public, anon, authenticated;
grant execute on function public.batata_verify_cron_jobs()
  to service_role;
