-- Mission 280 — ended_at must be set when status=ended (A3 observation).
begin;

create or replace function public.batata_lives_ended_at_guard()
returns trigger
language plpgsql
as $fn$
begin
  if lower(trim(coalesce(NEW.status, ''))) = 'ended'
     and NEW.ended_at is null then
    NEW.ended_at := timezone('utc', now());
  end if;
  return NEW;
end;
$fn$;

drop trigger if exists trg_batata_lives_ended_at_guard on public.lives;
create trigger trg_batata_lives_ended_at_guard
before insert or update of status, ended_at on public.lives
for each row execute function public.batata_lives_ended_at_guard();

update public.lives
set ended_at = coalesce(ended_at, went_live_at, created_at, timezone('utc', now()))
where status = 'ended' and ended_at is null;

commit;
