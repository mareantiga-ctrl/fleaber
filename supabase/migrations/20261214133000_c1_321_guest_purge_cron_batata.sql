-- Mission 321 / LM-00699 — schedule purge of expired commerce guest sessions.
-- Function already exists (service_role only); cron was missing.

do $$
begin
  if exists (
    select 1 from cron.job where jobname = 'batata-guest-sessions-purge'
  ) then
    perform cron.unschedule('batata-guest-sessions-purge');
  end if;
  perform cron.schedule(
    'batata-guest-sessions-purge',
    '23 * * * *',
    $cron$select public.batata_commerce_guest_sessions_purge_expired(2000);$cron$
  );
exception
  when undefined_table then
    raise notice 'cron.job missing — guest purge schedule skipped';
  when others then
    raise notice 'guest purge cron schedule: %', SQLERRM;
end $$;

-- One-shot heal of currently expired unrevoked sessions (safe revoke only).
select public.batata_commerce_guest_sessions_purge_expired(5000);
