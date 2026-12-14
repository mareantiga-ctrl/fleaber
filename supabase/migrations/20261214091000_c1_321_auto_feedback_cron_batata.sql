-- Mission 321 / LM-01618 / OWN-E86-AUTO-FEEDBACK-CRON-MISSING
-- Repor schedule do feedback automático 48h (service_role / cron only).

do $$
begin
  if exists (
    select 1 from cron.job where jobname = 'batata-auto-feedback-48h'
  ) then
    perform cron.unschedule('batata-auto-feedback-48h');
  end if;
  -- Hourly: batata_generate_auto_feedback already gates on 48h elapsed.
  perform cron.schedule(
    'batata-auto-feedback-48h',
    '17 * * * *',
    $cron$select public.batata_generate_auto_feedback(now());$cron$
  );
exception
  when undefined_table then
    raise notice 'cron.job missing — auto-feedback schedule skipped';
  when others then
    raise notice 'auto-feedback cron schedule: %', SQLERRM;
end $$;

revoke all on function public.batata_generate_auto_feedback(timestamptz)
  from public, anon, authenticated;
grant execute on function public.batata_generate_auto_feedback(timestamptz)
  to service_role;
