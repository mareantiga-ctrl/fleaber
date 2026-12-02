-- ZIP 208 Fase B+C — ACL/oráculos + desactivar pagamentos externos (206)
-- Preserva 207 + 208A.

-- ---------------------------------------------------------------------------
-- C: off-platform disabled (backend first)
-- ---------------------------------------------------------------------------
create or replace function public.batata_commerce_checkout_confirm_off_platform(
  p_attempt_id uuid,
  p_proof_url text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  -- ZIP208 / ZIP206: novas confirmações externas proibidas (histórico intacto)
  return jsonb_build_object(
    'ok', false,
    'error', 'off_platform_disabled',
    'message', 'Pagamento fora da Fleaber já não está disponível. Usa o checkout na app.'
  );
end;
$$;

revoke all on function public.batata_commerce_checkout_confirm_off_platform(uuid, text) from public;
revoke all on function public.batata_commerce_checkout_confirm_off_platform(uuid, text) from anon, authenticated;
grant execute on function public.batata_commerce_checkout_confirm_off_platform(uuid, text) to service_role;

-- Detector: só métodos de pagamento externos (NÃO modalidades de envio mão)
create or replace function public.batata_is_off_platform_payment(p_method text)
returns boolean
language sql
immutable
as $function$
  select public.batata_normalize_payment_method(p_method) in (
    'mb way',
    'mb_way',
    'mb-way',
    'mbway',
    'transferencia',
    'transferência',
    'transfer',
    'transf',
    'pagamento directo',
    'pagamento direto',
    'pagamento_directo',
    'pagamento_direto',
    'directo',
    'direto',
    'combinado',
    'combinada',
    'pagamento direto ao vendedor (mb way/transf)',
    'pagamento directo ao vendedor (mb way/transf)',
    'pagamento direto ao vendedor',
    'pagamento directo ao vendedor'
  );
$function$;

-- ---------------------------------------------------------------------------
-- C8-F-007: oráculo wallet só self / service
-- ---------------------------------------------------------------------------
create or replace function public.batata_account_has_active_obligations(p_user_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $function$
declare
  v_active_orders int := 0;
  v_open_disputes int := 0;
  v_active_lives int := 0;
  v_wallet_balance numeric := 0;
  v_reasons text[] := '{}';
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_self boolean := false;
begin
  if p_user_id is null then
    return jsonb_build_object('blocked', true, 'reasons', jsonb_build_array('user_id_required'));
  end if;

  v_self :=
    v_role = 'service_role'
    or (v_uid is not null and v_uid = p_user_id);

  select count(*)::int into v_active_orders
  from public.orders o
  where (o.buyer_id = p_user_id or o.seller_id = p_user_id)
    and lower(trim(coalesce(o.status, ''))) not in (
      'concluido', 'concluído', 'cancelado', 'cancelled', 'devolvida'
    );

  select count(*)::int into v_open_disputes
  from public.order_disputes d
  join public.orders o on o.id = d.order_id
  where (o.buyer_id = p_user_id or o.seller_id = p_user_id)
    and lower(trim(coalesce(d.status, ''))) is distinct from 'recusada'
    and lower(trim(coalesce(d.status, ''))) is distinct from 'resolvida'
    and lower(trim(coalesce(d.status, ''))) is distinct from 'fechada';

  begin
    select count(*)::int into v_active_lives
    from public.lives l
    where coalesce(l.seller_id, l.vendedor_id) = p_user_id
      and coalesce(l.is_active, false) = true;
  exception when undefined_table then
    v_active_lives := 0;
  end;

  if v_self then
    begin
      select coalesce(w.balance, 0) into v_wallet_balance
      from public.wallets w
      where w.id = p_user_id;
    exception when others then
      v_wallet_balance := 0;
    end;
  else
    v_wallet_balance := null;
  end if;

  if v_active_orders > 0 then
    v_reasons := array_append(v_reasons, 'active_orders:' || v_active_orders::text);
  end if;
  if v_open_disputes > 0 then
    v_reasons := array_append(v_reasons, 'open_disputes:' || v_open_disputes::text);
  end if;
  if v_active_lives > 0 then
    v_reasons := array_append(v_reasons, 'active_lives:' || v_active_lives::text);
  end if;
  if v_self and coalesce(v_wallet_balance, 0) > 0.009 then
    v_reasons := array_append(v_reasons, 'wallet_balance:' || v_wallet_balance::text);
  end if;

  return jsonb_build_object(
    'blocked', coalesce(array_length(v_reasons, 1), 0) > 0,
    'reasons', to_jsonb(v_reasons),
    'active_orders', v_active_orders,
    'open_disputes', v_open_disputes,
    'active_lives', v_active_lives,
    'wallet_balance', case when v_self then v_wallet_balance else null end
  );
end;
$function$;

-- ---------------------------------------------------------------------------
-- C8-F-008: throttle guest session create
-- ---------------------------------------------------------------------------
create or replace function public.batata_commerce_guest_session_create(
  p_ttl_seconds integer default 86400
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $function$
declare
  v_id uuid := gen_random_uuid();
  v_token text;
  v_hash text;
  v_ttl int := least(greatest(coalesce(p_ttl_seconds, 86400), 900), 86400);
  v_exp timestamptz;
  v_recent int := 0;
begin
  select count(*)::int into v_recent
  from public.commerce_guest_sessions g
  where g.created_at > timezone('utc', now()) - interval '10 minutes';

  if v_recent >= 40 then
    return jsonb_build_object('ok', false, 'error', 'guest_session_rate_limited');
  end if;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  v_hash := encode(extensions.digest(v_token, 'sha256'), 'hex');
  v_exp := timezone('utc', now()) + make_interval(secs => v_ttl);

  insert into public.commerce_guest_sessions (id, token_hash, expires_at)
  values (v_id, v_hash, v_exp);

  return jsonb_build_object(
    'ok', true,
    'guest_session_id', v_id,
    'guest_token', v_token,
    'expires_at', v_exp
  );
end;
$function$;

-- ---------------------------------------------------------------------------
-- C6-F-003: peek moloni só service
-- ---------------------------------------------------------------------------
revoke all on function public.peek_moloni_next_references(integer) from public;
revoke all on function public.peek_moloni_next_references(integer) from anon, authenticated;
grant execute on function public.peek_moloni_next_references(integer) to service_role;

-- ---------------------------------------------------------------------------
-- C6-F-007: signup challenges / simulate — restringir simulate a service/auth admin
-- ---------------------------------------------------------------------------
revoke all on function public.signup_guard_simulate(jsonb) from public;
revoke all on function public.signup_guard_simulate(jsonb) from anon, authenticated;
grant execute on function public.signup_guard_simulate(jsonb) to service_role;
-- supabase_auth_admin may not exist in all envs
do $$
begin
  grant execute on function public.signup_guard_simulate(jsonb) to supabase_auth_admin;
exception when undefined_object then
  null;
end $$;

revoke all on table public.signup_challenges from public;
revoke all on table public.signup_challenges from anon, authenticated;
grant select, insert, update on table public.signup_challenges to service_role;

-- ---------------------------------------------------------------------------
-- C7-F-022: payment_in_progress sem orders.updated_at
-- (patch cirúrgico em apply_fase_bc_208.py)
-- ---------------------------------------------------------------------------

-- profiles: desactivar flag externos se existir
do $$
begin
  if exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='profiles'
      and column_name='external_payments_enabled'
  ) then
    execute 'update public.profiles set external_payments_enabled = false where coalesce(external_payments_enabled, true) = true';
  end if;
end $$;

notify pgrst, 'reload schema';
