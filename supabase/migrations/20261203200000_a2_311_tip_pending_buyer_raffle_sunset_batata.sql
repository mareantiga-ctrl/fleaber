-- Mission 311 A2 — F-309-001 tip pending (service_role + trusted buyer) + AD-311-04 raffle sunset.
-- Policy: NO-GO comercial · Stripe TEST · no destructive history deletes · no excessive grants.
-- batata_create_live_tip_pending stays EXECUTE service_role only (Edge after JWT auth).
-- Credit still only via batata_settle_live_tip_from_stripe after verified tip_settle proof.

-- ---------------------------------------------------------------------------
-- 1) Tip pending: accept p_buyer_id only from service_role; keep auth.uid() path
-- ---------------------------------------------------------------------------
create or replace function public.batata_create_live_tip_pending(
  p_live_id uuid,
  p_seller_id uuid,
  p_amount numeric,
  p_message text default null,
  p_stripe_session_id text default null,
  p_buyer_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text := coalesce(auth.role(), '');
  v_buyer_id uuid := auth.uid();
  v_tip_id uuid;
  v_fee numeric;
  v_seller_amount numeric;
  v_live_seller uuid;
  v_note text;
  v_amount numeric;
begin
  if v_buyer_id is null then
    if v_role = 'service_role' and p_buyer_id is not null then
      v_buyer_id := p_buyer_id;
    else
      raise exception 'Tem de iniciar sessão para enviar gorjeta.';
    end if;
  elsif p_buyer_id is not null and p_buyer_id is distinct from v_buyer_id then
    raise exception 'buyer_mismatch' using errcode = '42501';
  end if;

  if p_seller_id is null or p_seller_id = v_buyer_id then
    raise exception 'Vendedor inválido para gorjeta.';
  end if;

  if p_live_id is null then
    raise exception 'Direto obrigatório para gorjeta.';
  end if;

  v_amount := round(coalesce(p_amount, 0), 2);
  if v_amount < 1 then
    raise exception 'Valor mínimo de gorjeta: 1 €.';
  end if;
  if v_amount > 500 then
    raise exception 'Valor máximo de gorjeta: 500 €.';
  end if;

  select coalesce(seller_id, vendedor_id) into v_live_seller
  from public.lives
  where id = p_live_id;

  if v_live_seller is null then
    raise exception 'Direto não encontrado.';
  end if;

  if v_live_seller <> p_seller_id then
    raise exception 'O vendedor não corresponde a este direto.';
  end if;

  v_fee := public.batata_live_tip_processing_fee(v_amount);
  v_seller_amount := public.batata_live_tip_seller_amount(v_amount);
  v_note := nullif(trim(coalesce(p_message, '')), '');

  insert into public.live_tips (
    live_id,
    buyer_id,
    seller_id,
    amount,
    processing_fee,
    seller_amount,
    message,
    payment_source,
    status,
    stripe_session_id
  ) values (
    p_live_id,
    v_buyer_id,
    p_seller_id,
    v_amount,
    v_fee,
    v_seller_amount,
    v_note,
    'stripe',
    'pending',
    nullif(trim(coalesce(p_stripe_session_id, '')), '')
  )
  returning id into v_tip_id;

  return v_tip_id;
end;
$$;

revoke all on function public.batata_create_live_tip_pending(uuid, uuid, numeric, text, text, uuid)
  from public, anon, authenticated;
grant execute on function public.batata_create_live_tip_pending(uuid, uuid, numeric, text, text, uuid)
  to service_role;

-- Drop older 5-arg overload if present (Edge must use 6-arg with p_buyer_id).
do $$
begin
  if exists (
    select 1
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname = 'batata_create_live_tip_pending'
      and pg_get_function_identity_arguments(p.oid) =
        'p_live_id uuid, p_seller_id uuid, p_amount numeric, p_message text, p_stripe_session_id text'
  ) then
    execute 'drop function public.batata_create_live_tip_pending(uuid, uuid, numeric, text, text)';
  end if;
end $$;

-- Internal tip credit helper: never JWT-callable.
revoke all on function public.batata_wallet_apply_tip_once(uuid, uuid, numeric, text, text)
  from public, anon, authenticated;
grant execute on function public.batata_wallet_apply_tip_once(uuid, uuid, numeric, text, text)
  to service_role;

-- ---------------------------------------------------------------------------
-- 2) Raffle sunset — block create / join / new tickets; keep history + wind-down
-- ---------------------------------------------------------------------------
create or replace function public.batata_assert_new_raffles_discontinued()
returns void
language plpgsql
stable
as $$
begin
  raise exception using
    errcode = 'P0001',
    message = 'rifa_descontinuada',
    detail = 'As rifas foram descontinuadas. Já não é possível criar nem participar em novas rifas.';
end;
$$;

revoke all on function public.batata_assert_new_raffles_discontinued()
  from public, anon;
grant execute on function public.batata_assert_new_raffles_discontinued()
  to authenticated, service_role;

create or replace function public.batata_create_live_raffle(
  p_live_id uuid,
  p_title text,
  p_description text default null,
  p_photo_url text default null,
  p_estimated_value_eur numeric default null,
  p_winner_count integer default 1,
  p_ends_at timestamptz default null,
  p_activate boolean default true,
  p_show_public_leaderboard boolean default true,
  p_live_item_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  -- Soft JSON denial (no RAISE) so clients get a stable error object.
  return jsonb_build_object(
    'ok', false,
    'error', 'rifa_descontinuada',
    'message', 'As rifas foram descontinuadas.'
  );
end;
$$;

revoke all on function public.batata_create_live_raffle(
  uuid, text, text, text, numeric, integer, timestamptz, boolean, boolean, uuid
) from public, anon;
grant execute on function public.batata_create_live_raffle(
  uuid, text, text, text, numeric, integer, timestamptz, boolean, boolean, uuid
) to authenticated, service_role;

create or replace function public.batata_activate_live_raffle(p_raffle_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  return jsonb_build_object('ok', false, 'error', 'rifa_descontinuada');
end;
$$;

create or replace function public.batata_join_live_raffle(p_raffle_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  return jsonb_build_object('ok', false, 'error', 'rifa_descontinuada');
end;
$$;

create or replace function public.batata_claim_live_raffle_share_intent(p_raffle_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  return jsonb_build_object('ok', false, 'error', 'rifa_descontinuada');
end;
$$;

create or replace function public.batata_award_live_raffle_purchase_bonus(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  -- No new raffle tickets from purchases after sunset.
  return jsonb_build_object('ok', true, 'skipped', 'rifa_descontinuada');
end;
$$;

create or replace function public.batata_ensure_live_raffle_referral_link(p_raffle_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  return jsonb_build_object('ok', false, 'error', 'rifa_descontinuada');
end;
$$;

create or replace function public.batata_register_live_raffle_referral_visit(
  p_live_id uuid,
  p_code text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  return jsonb_build_object('ok', false, 'error', 'rifa_descontinuada');
end;
$$;

create or replace function public.batata_qualify_live_raffle_referral_visits(p_live_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  return jsonb_build_object('ok', true, 'skipped', 'rifa_descontinuada', 'qualified', 0);
end;
$$;

-- Follow trigger must not mint tickets after sunset.
create or replace function public.batata_live_raffle_on_follow_insert()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  return NEW;
end;
$$;

-- Belt: block brand-new live_raffles rows (defense in depth; history kept).
create or replace function public.batata_live_raffles_block_new_insert()
returns trigger
language plpgsql
as $$
begin
  raise exception using
    errcode = 'P0001',
    message = 'rifa_descontinuada',
    detail = 'As rifas foram descontinuadas.';
end;
$$;

drop trigger if exists trg_batata_live_raffles_block_new_insert on public.live_raffles;
create trigger trg_batata_live_raffles_block_new_insert
  before insert on public.live_raffles
  for each row
  execute function public.batata_live_raffles_block_new_insert();

create or replace function public.batata_award_live_raffle_tickets(
  p_raffle_id uuid,
  p_user_id uuid,
  p_action_type text,
  p_tickets_delta integer,
  p_source_id text,
  p_metadata jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  -- Sunset: no new ticket minting (history rows kept).
  return jsonb_build_object(
    'ok', true,
    'skipped', 'rifa_descontinuada',
    'tickets', 0
  );
end;
$$;

-- F-309-007: historical raffle state must not expose profiles.full_name.
do $$
declare
  r record;
  v_def text;
  v_n int := 0;
begin
  for r in
    select p.oid
    from pg_proc p
    where p.proname = 'batata_get_live_raffle_state'
      and p.pronamespace = 'public'::regnamespace
  loop
    v_def := pg_get_functiondef(r.oid);
    if position('p.full_name' in v_def) > 0 then
      v_def := replace(
        v_def,
        'coalesce(p.full_name, ''Participante'')',
        'coalesce(nullif(trim(p.handle), ''''), nullif(trim(p.handle_suggested), ''''), ''Participante'')'
      );
      v_def := replace(
        v_def,
        'coalesce(nullif(trim(p.full_name), ''''), ''Participante'')',
        'coalesce(nullif(trim(p.handle), ''''), nullif(trim(p.handle_suggested), ''''), ''Participante'')'
      );
      execute v_def;
      v_n := v_n + 1;
    end if;
  end loop;
  if v_n < 1 then
    raise notice 'batata_get_live_raffle_state: no full_name patch applied';
  end if;
end $$;

comment on function public.batata_assert_new_raffles_discontinued() is
  'Mission 311: new raffles discontinued; historical rows preserved; get_state/close/cancel/draw wind-down remain.';

notify pgrst, 'reload schema';
