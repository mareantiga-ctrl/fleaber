-- C1 ZIP 203 / C6-F-005 — impedir escalada admin via raw_user_meta_data.user_type
-- Backup/reversão: repor funções a partir de 20261029180000 + 20260829150000.

create or replace function public.batata_normalize_signup_user_type(p_raw text)
returns text
language plpgsql
immutable
as $fn$
declare
  v text := lower(trim(coalesce(p_raw, '')));
begin
  if v in ('comprador', 'buyer', 'client', 'cliente') then
    return 'comprador';
  end if;
  -- Qualquer outro valor (incl. admin/admim/administrador/administracao/vazio) → vendedor.
  -- Admin NUNCA nasce de metadados de signup.
  if v in (
    'admin', 'admim', 'administrador', 'administracao', 'administração',
    'superadmin', 'staff', 'root'
  ) then
    return 'vendedor';
  end if;
  if v in ('vendedor', 'seller', 'trader') or v = '' then
    return 'vendedor';
  end if;
  return 'vendedor';
end;
$fn$;

comment on function public.batata_normalize_signup_user_type(text) is
  'C6-F-005: signup só comprador|vendedor; nunca admin a partir de metadados.';

create or replace function public.batata_handle_new_user_profile()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_has_user_type boolean;
  v_has_phone boolean;
  v_user_type text;
begin
  if exists (select 1 from public.profiles p where p.id = new.id) then
    return new;
  end if;

  select exists (
    select 1 from information_schema.columns
    where table_schema = 'public'
      and table_name = 'profiles'
      and column_name = 'user_type'
  ) into v_has_user_type;

  select exists (
    select 1 from information_schema.columns
    where table_schema = 'public'
      and table_name = 'profiles'
      and column_name = 'phone'
  ) into v_has_phone;

  v_user_type := public.batata_normalize_signup_user_type(
    new.raw_user_meta_data->>'user_type'
  );

  if v_has_user_type and v_has_phone then
    insert into public.profiles (id, full_name, phone, user_type)
    values (
      new.id,
      coalesce(
        nullif(trim(new.raw_user_meta_data->>'full_name'), ''),
        nullif(trim(new.raw_user_meta_data->>'name'), ''),
        nullif(split_part(coalesce(new.email, ''), '@', 1), ''),
        'Utilizador'
      ),
      nullif(trim(coalesce(new.raw_user_meta_data->>'phone', '')), ''),
      v_user_type
    );
  elsif v_has_user_type then
    insert into public.profiles (id, full_name, user_type)
    values (
      new.id,
      coalesce(
        nullif(trim(new.raw_user_meta_data->>'full_name'), ''),
        nullif(trim(new.raw_user_meta_data->>'name'), ''),
        nullif(split_part(coalesce(new.email, ''), '@', 1), ''),
        'Utilizador'
      ),
      v_user_type
    );
  else
    insert into public.profiles (id, full_name)
    values (
      new.id,
      coalesce(
        nullif(trim(new.raw_user_meta_data->>'full_name'), ''),
        nullif(trim(new.raw_user_meta_data->>'name'), ''),
        nullif(split_part(coalesce(new.email, ''), '@', 1), ''),
        'Utilizador'
      )
    );
  end if;
  return new;
exception when others then
  raise notice 'batata_handle_new_user_profile: %', sqlerrm;
  return new;
end;
$$;

create or replace function public.batata_profiles_guard_user_type()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_norm text;
begin
  -- INSERT (trigger auth → security definer sem JWT): normalizar sempre.
  if TG_OP = 'INSERT' then
    NEW.user_type := public.batata_normalize_signup_user_type(NEW.user_type);
    return NEW;
  end if;

  -- UPDATE: JWT autenticado nunca muda user_type; service_role/postgres pode.
  if TG_OP = 'UPDATE' then
    if v_uid is not null and v_role = 'authenticated' then
      NEW.user_type := OLD.user_type;
      return NEW;
    end if;
    -- service / postgres: ainda bloqueia promover para admin via API se papel for authenticated
    -- (já coberto). Para outros roles, normalizar strings admin acidentais só se OLD não era admin.
    v_norm := lower(trim(coalesce(NEW.user_type, '')));
    if lower(trim(coalesce(OLD.user_type, ''))) not in (
         'admin', 'admim', 'administrador', 'administracao', 'administração'
       )
       and v_norm in (
         'admin', 'admim', 'administrador', 'administracao', 'administração',
         'superadmin', 'staff', 'root'
       )
       and v_role is distinct from 'service_role'
       and current_user not in ('postgres', 'supabase_admin') then
      NEW.user_type := public.batata_normalize_signup_user_type(NEW.user_type);
    end if;
  end if;

  return NEW;
end;
$fn$;

drop trigger if exists trg_batata_profiles_guard_user_type on public.profiles;
create trigger trg_batata_profiles_guard_user_type
  before insert or update on public.profiles
  for each row
  execute function public.batata_profiles_guard_user_type();

comment on function public.batata_profiles_guard_user_type() is
  'C6-F-005: INSERT normaliza user_type; UPDATE JWT imutável; sem admin via metadados.';

-- Defense-in-depth: batata_set_seller_risk_status só service_role ou admin REAL já existente.
-- (função já verifica batata_is_admin; com signup fixo, JWT novo não passa.)

notify pgrst, 'reload schema';
