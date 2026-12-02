-- C1 ZIP 195 — restantes falhas RT (sem alterar arquitectura comercial).
-- IDs: C5-F-004, C4-F-R9-005, C5-F-006, C4-F-006 (rate-limit), verify 194.
-- A função batata_reserve_with_policy é patchada pelo applyer a partir da def PROD.

BEGIN;

-- ---------------------------------------------------------------------------
-- C4-F-R9-005 — TTL default + JWT não forja expires no passado
-- ---------------------------------------------------------------------------
create or replace function public.batata_orders_guard_reservation_expires()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_st text;
begin
  v_st := lower(trim(coalesce(NEW.status, '')));

  -- Hold sem TTL: definir +5 dias (contrato app).
  if TG_OP = 'INSERT'
     and v_st in ('reserva_pendente', 'reservado')
     and NEW.reservation_expires_at is null then
    NEW.reservation_expires_at := timezone('utc', now()) + interval '5 days';
  end if;

  if v_uid is null or v_role is distinct from 'authenticated' then
    return NEW;
  end if;

  if TG_OP = 'UPDATE'
     and NEW.reservation_expires_at is distinct from OLD.reservation_expires_at then
    -- Buyer/seller JWT: não aceitar expires no passado.
    if NEW.reservation_expires_at is not null
       and NEW.reservation_expires_at < timezone('utc', now()) then
      NEW.reservation_expires_at := OLD.reservation_expires_at;
    end if;
    -- Se OLD era NULL e NEW passado — já bloqueado acima; se NEW null, repor default hold.
    if NEW.reservation_expires_at is null
       and v_st in ('reserva_pendente', 'reservado') then
      NEW.reservation_expires_at := timezone('utc', now()) + interval '5 days';
    end if;
  end if;

  return NEW;
end;
$fn$;

drop trigger if exists trg_batata_orders_guard_reservation_expires on public.orders;
create trigger trg_batata_orders_guard_reservation_expires
  before insert or update on public.orders
  for each row
  execute function public.batata_orders_guard_reservation_expires();

-- ---------------------------------------------------------------------------
-- C4-F-006 — rate-limit INSERT JWT (app continua a usar REST; sem ban total)
-- ---------------------------------------------------------------------------
create or replace function public.batata_orders_guard_insert_rate()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_n integer;
begin
  if v_uid is null or v_role is distinct from 'authenticated' then
    return NEW;
  end if;
  if NEW.buyer_id is distinct from v_uid then
    return NEW; -- outras policies tratam
  end if;

  select count(*)::int into v_n
  from public.orders o
  where o.buyer_id = v_uid
    and lower(trim(coalesce(o.status, ''))) in ('reserva_pendente', 'reservado')
    and o.created_at > timezone('utc', now()) - interval '1 hour';

  if v_n >= 15 then
    raise exception 'batata_order_insert_rate_limited'
      using errcode = 'P0001',
            hint = 'Demasiadas reservas abertas na última hora. Usa a app normalmente ou cancela holds antigos.';
  end if;
  return NEW;
end;
$fn$;

drop trigger if exists trg_batata_orders_guard_insert_rate on public.orders;
create trigger trg_batata_orders_guard_insert_rate
  before insert on public.orders
  for each row
  execute function public.batata_orders_guard_insert_rate();

comment on function public.batata_orders_guard_insert_rate() is
  'C4-F-006: mitiga spam REST. Ban total INSERT→só RPC exige GO (app usa OrdersTable.insert).';

-- ---------------------------------------------------------------------------
-- C5-F-006 — validação profiles (sanitizar + CHECK)
-- ---------------------------------------------------------------------------
update public.profiles
set phone = null
where phone is not null and char_length(phone) > 32;

update public.profiles
set full_name = nullif(trim(full_name), '')
where full_name is not null and trim(full_name) = '';

update public.profiles
set shipping_line1 = left(shipping_line1, 200)
where shipping_line1 is not null and char_length(shipping_line1) > 200;

update public.profiles
set shipping_line2 = left(shipping_line2, 200)
where shipping_line2 is not null and char_length(shipping_line2) > 200;

do $prof$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'profiles_phone_len_chk'
      and conrelid = 'public.profiles'::regclass
  ) then
    alter table public.profiles
      add constraint profiles_phone_len_chk
      check (phone is null or char_length(phone) <= 32);
  end if;

  if not exists (
    select 1 from pg_constraint
    where conname = 'profiles_shipping_line1_len_chk'
      and conrelid = 'public.profiles'::regclass
  ) then
    alter table public.profiles
      add constraint profiles_shipping_line1_len_chk
      check (shipping_line1 is null or char_length(shipping_line1) <= 200);
  end if;

  if not exists (
    select 1 from pg_constraint
    where conname = 'profiles_shipping_line2_len_chk'
      and conrelid = 'public.profiles'::regclass
  ) then
    alter table public.profiles
      add constraint profiles_shipping_line2_len_chk
      check (shipping_line2 is null or char_length(shipping_line2) <= 200);
  end if;

  -- Nome: permitir null; bloquear string só espaços via trigger (CHECK trim em UPDATE).
end;
$prof$;

create or replace function public.batata_profiles_guard_validation()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
begin
  if NEW.full_name is not null and trim(NEW.full_name) = '' then
    raise exception 'batata_profile_full_name_empty'
      using errcode = 'P0001';
  end if;
  if NEW.phone is not null and char_length(NEW.phone) > 32 then
    raise exception 'batata_profile_phone_too_long'
      using errcode = 'P0001';
  end if;
  if NEW.shipping_line1 is not null and char_length(NEW.shipping_line1) > 200 then
    raise exception 'batata_profile_shipping_too_long'
      using errcode = 'P0001';
  end if;
  if NEW.shipping_line2 is not null and char_length(NEW.shipping_line2) > 200 then
    raise exception 'batata_profile_shipping_too_long'
      using errcode = 'P0001';
  end if;
  return NEW;
end;
$fn$;

drop trigger if exists trg_batata_profiles_guard_validation on public.profiles;
create trigger trg_batata_profiles_guard_validation
  before insert or update on public.profiles
  for each row
  execute function public.batata_profiles_guard_validation();

notify pgrst, 'reload schema';

commit;
