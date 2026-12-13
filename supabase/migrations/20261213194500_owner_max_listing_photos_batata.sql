-- Owner listing photo cap override (per-account).
-- Default remains client-side 10; profiles.max_listing_photos raises only for
-- allowlisted accounts (Owner Gmail). Hub + App share SellerProductFormWidget.
-- PROD only apply via CredMan; never touch TEST fxdknzrqjenzqcvnwqqq.

alter table public.profiles
  add column if not exists max_listing_photos integer;

comment on column public.profiles.max_listing_photos is
  'Optional per-account listing photo cap for Criar anúncio (App+Hub). NULL = client default (10). Owner Gmail may be set to 25.';

do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conname = 'profiles_max_listing_photos_range_chk'
      and conrelid = 'public.profiles'::regclass
  ) then
    alter table public.profiles
      add constraint profiles_max_listing_photos_range_chk
      check (
        max_listing_photos is null
        or (max_listing_photos >= 1 and max_listing_photos <= 50)
      );
  end if;
end $$;

create or replace function public.batata_profiles_guard_max_listing_photos()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  -- Clients must not self-raise the listing photo quota.
  if tg_op = 'INSERT' then
    if new.max_listing_photos is not null
       and coalesce(auth.role(), '') is distinct from 'service_role'
       and not coalesce(public.batata_is_admin(), false) then
      new.max_listing_photos := null;
    end if;
    return new;
  end if;

  if new.max_listing_photos is distinct from old.max_listing_photos
     and coalesce(auth.role(), '') is distinct from 'service_role'
     and not coalesce(public.batata_is_admin(), false) then
    new.max_listing_photos := old.max_listing_photos;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_batata_profiles_guard_max_listing_photos on public.profiles;
create trigger trg_batata_profiles_guard_max_listing_photos
  before insert or update on public.profiles
  for each row
  execute function public.batata_profiles_guard_max_listing_photos();

comment on function public.batata_profiles_guard_max_listing_photos() is
  'Blocks non-service/non-admin clients from changing profiles.max_listing_photos.';
