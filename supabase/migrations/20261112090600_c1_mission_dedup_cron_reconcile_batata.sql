-- C1 mission · C8-N05 / C3: remove duplicate reconcile schedules (keep Vault-era 10/11).
-- Keep SQL expire job 7. Unschedule invoke duplicates 8 and 9 if 10/11 exist.

do $$
declare
  has_10 boolean;
  has_11 boolean;
begin
  select exists(select 1 from cron.job where jobid = 10) into has_10;
  select exists(select 1 from cron.job where jobid = 11) into has_11;

  if has_10 then
    if exists(select 1 from cron.job where jobid = 8) then
      perform cron.unschedule(8);
    end if;
  end if;
  if has_11 then
    if exists(select 1 from cron.job where jobid = 9) then
      perform cron.unschedule(9);
    end if;
  end if;
end $$;
