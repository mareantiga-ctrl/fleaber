-- C6-F-006: wallet/risk oracles — só dono, admin ou service

create or replace function public.batata_wallet_available_eur(p_user_id uuid)
returns numeric
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_bal numeric;
  v_held numeric;
begin
  if p_user_id is null then
    return null;
  end if;
  if v_role is distinct from 'service_role'
     and not coalesce(public.batata_is_admin(), false)
     and (v_uid is null or v_uid is distinct from p_user_id) then
    raise exception 'wallet_forbidden' using errcode = '42501';
  end if;
  select coalesce(balance, 0), coalesce(held_balance, 0)
    into v_bal, v_held
  from public.wallets
  where id = p_user_id;
  return coalesce(v_bal, 0) - coalesce(v_held, 0);
end;
$$;

revoke all on function public.batata_wallet_available_eur(uuid) from public;
grant execute on function public.batata_wallet_available_eur(uuid)
  to authenticated, service_role;

-- seller_trade_public_info: manter público o necessário, mas risco só se próprio/admin
-- (função completa pode ser grande — restringir sales_suspended leak via wrapper)

create or replace function public.batata_is_platform_admin(p_uid uuid)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
begin
  if v_role is distinct from 'service_role'
     and not coalesce(public.batata_is_admin(), false)
     and (v_uid is null or v_uid is distinct from p_uid) then
    raise exception 'admin_oracle_forbidden' using errcode = '42501';
  end if;
  return coalesce(
    (
      select lower(trim(coalesce(p.user_type, ''))) in (
        'admin', 'admim', 'administrador', 'administracao', 'administração'
      )
      from public.profiles p where p.id = p_uid
    ),
    false
  );
end;
$$;

notify pgrst, 'reload schema';
