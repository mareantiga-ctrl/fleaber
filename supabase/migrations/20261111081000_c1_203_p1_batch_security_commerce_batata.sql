-- C1 ZIP 203 — lote P1/P2 segurança + comércio (C6/C7)
-- Não substituir guards existentes sem preservar comportamento.

-- ---------------------------------------------------------------------------
-- C6-F-002: estados OAuth Moloni (CSRF state)
-- ---------------------------------------------------------------------------
create table if not exists public.moloni_oauth_states (
  state text primary key,
  actor_id uuid null,
  created_at timestamptz not null default timezone('utc', now()),
  expires_at timestamptz not null
);
alter table public.moloni_oauth_states enable row level security;
revoke all on table public.moloni_oauth_states from public, anon, authenticated;
grant all on table public.moloni_oauth_states to service_role;

-- ---------------------------------------------------------------------------
-- C7-F-004: guaranteed hold deve pin product + qty
-- ---------------------------------------------------------------------------
create or replace function public.batata_commerce_line_availability(
  p_product_id uuid,
  p_need_qty integer,
  p_buyer_id uuid,
  p_reservation_request_id uuid default null,
  p_exclude_order_ids uuid[] default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_need int := greatest(coalesce(p_need_qty, 1), 1);
  v_check jsonb;
  v_req public.live_reservation_requests%rowtype;
  v_guaranteed boolean := false;
  v_li_product uuid;
begin
  if p_product_id is null then
    return jsonb_build_object('ok', false, 'error', 'missing_product', 'available', false);
  end if;

  if p_reservation_request_id is not null then
    select * into v_req from public.live_reservation_requests where id = p_reservation_request_id;
    if v_req.id is not null
       and v_req.buyer_id is not distinct from p_buyer_id
       and lower(trim(coalesce(v_req.status, ''))) = 'accepted'
       and (
         v_req.expires_at is null
         or v_req.expires_at > timezone('utc', now())
       ) then
      select li.product_id into v_li_product
      from public.live_items li
      where li.id = v_req.live_item_id;
      if v_li_product is distinct from p_product_id then
        return jsonb_build_object(
          'ok', false,
          'available', false,
          'guaranteed', false,
          'error', 'reservation_product_mismatch',
          'need', v_need
        );
      end if;
      if v_need > greatest(coalesce(v_req.requested_qty, 1), 1) then
        return jsonb_build_object(
          'ok', false,
          'available', false,
          'guaranteed', false,
          'error', 'reservation_qty_exceeded',
          'need', v_need,
          'reserved_qty', coalesce(v_req.requested_qty, 1)
        );
      end if;
      v_guaranteed := true;
    end if;
  end if;

  if v_guaranteed then
    return jsonb_build_object(
      'ok', true,
      'available', true,
      'guaranteed', true,
      'need', v_need,
      'reason', 'guaranteed_hold'
    );
  end if;

  v_check := public.batata_product_checkout_available(
    p_product_id,
    null,
    v_need,
    p_exclude_order_ids
  );

  return jsonb_build_object(
    'ok', coalesce((v_check->>'ok')::boolean, false),
    'available', coalesce((v_check->>'ok')::boolean, false),
    'guaranteed', false,
    'need', v_need,
    'stock', v_check->'stock',
    'held', v_check->'held',
    'available_qty', v_check->'available',
    'reason', case
      when coalesce((v_check->>'ok')::boolean, false) then 'stock_ok'
      else coalesce(v_check->>'error', 'stock_insufficient')
    end
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- C7-F-005: allowlist exacta is_hand (sem substring)
-- ---------------------------------------------------------------------------
create or replace function public.batata_shipping_method_is_hand(p_method text)
returns boolean
language sql
immutable
as $$
  select lower(trim(coalesce(p_method, ''))) in (
    'hand', 'mao', 'mão',
    'entrega_mao', 'entrega_mão',
    'entrega em mao', 'entrega em mão',
    'levantamento',
    'entrega em mão (€0.00)', 'entrega em mao (€0.00)'
  );
$$;

-- ---------------------------------------------------------------------------
-- C7-F-018: seller_trade_profiles.verification_status — INSERT força pending
-- ---------------------------------------------------------------------------
create or replace function public.seller_trade_profiles_guard_status()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_role text := coalesce(auth.role(), '');
  v_admin boolean := coalesce(public.batata_is_admin(), false);
begin
  if TG_OP = 'INSERT' then
    if v_role = 'authenticated' and not v_admin then
      if lower(trim(coalesce(NEW.verification_status, ''))) in (
        'verified', 'rejected', 'aprovado', 'approved'
      ) then
        raise exception 'Estado inicial inválido' using errcode = '23514';
      end if;
      NEW.verification_status := coalesce(nullif(trim(NEW.verification_status), ''), 'none');
    end if;
    return NEW;
  end if;

  if TG_OP = 'UPDATE' then
    if v_role = 'authenticated' and not v_admin then
      if NEW.verification_status is distinct from OLD.verification_status then
        raise exception 'verification_status_immutable' using errcode = '42501';
      end if;
    end if;
  end if;
  return NEW;
end;
$fn$;

drop trigger if exists trg_seller_trade_profiles_guard on public.seller_trade_profiles;
create trigger trg_seller_trade_profiles_guard
  before insert or update on public.seller_trade_profiles
  for each row execute function public.seller_trade_profiles_guard_status();

-- ---------------------------------------------------------------------------
-- C7-F-015: freeze amount/expires_at após accept
-- ---------------------------------------------------------------------------
create or replace function public.batata_product_offers_guard_write()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_new_st text;
  v_old_st text;
begin
  if v_role is distinct from 'authenticated' or v_uid is null then
    return NEW;
  end if;

  if TG_OP = 'UPDATE' then
    v_new_st := lower(trim(coalesce(NEW.status, '')));
    v_old_st := lower(trim(coalesce(OLD.status, '')));

    if v_new_st = 'accepted' and v_old_st is distinct from 'accepted' then
      if OLD.expires_at is not null and OLD.expires_at <= now() then
        raise exception 'offer_expired' using errcode = '23514';
      end if;
      if NEW.expires_at is not null and NEW.expires_at <= now() then
        raise exception 'offer_expired' using errcode = '23514';
      end if;
    end if;

    -- Após accept: amount + expires_at imutáveis via JWT
    if v_old_st in ('accepted', 'awaiting_payment', 'paid', 'pago', 'purchased') then
      NEW.amount := OLD.amount;
      NEW.expires_at := OLD.expires_at;
      NEW.product_id := OLD.product_id;
      NEW.buyer_id := OLD.buyer_id;
      NEW.seller_id := OLD.seller_id;
      NEW.list_price := OLD.list_price;
    end if;
  end if;

  return NEW;
end;
$fn$;

-- ---------------------------------------------------------------------------
-- C7-F-002 / C7-F-009: JWT não sela portes nem campos de retenção
-- ---------------------------------------------------------------------------
create or replace function public.batata_orders_guard_finance_cols()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_role text := coalesce(auth.role(), '');
begin
  if v_role is distinct from 'authenticated' then
    return NEW;
  end if;

  if TG_OP = 'INSERT' then
    -- C7-F-002: buyer JWT não sela portes no insert REST
    NEW.shipping_cents_charged := null;
    NEW.funds_hold_until := null;
    NEW.withdrawal_exception_code := null;
    return NEW;
  end if;

  if TG_OP = 'UPDATE' then
    -- Após selo (RPC begin/service), JWT não altera portes.
    -- Se ainda NULL, permitir 1.ª escrita (RPC begin com JWT do buyer).
    if OLD.shipping_cents_charged is not null then
      NEW.shipping_cents_charged := OLD.shipping_cents_charged;
    end if;
    -- C7-F-009: retenção / canal / montantes pagos
    if OLD.funds_hold_until is not null then
      NEW.funds_hold_until := OLD.funds_hold_until;
    elsif NEW.funds_hold_until is not null
          and not coalesce(public.batata_is_admin(), false) then
      -- buyer/seller JWT não inventa hold
      NEW.funds_hold_until := null;
    end if;
    if OLD.withdrawal_exception_code is not null then
      NEW.withdrawal_exception_code := OLD.withdrawal_exception_code;
    else
      NEW.withdrawal_exception_code := null;
    end if;
    if OLD.commerce_channel is not null then
      NEW.commerce_channel := OLD.commerce_channel;
    end if;
    if OLD.amount_paid_cents is not null then
      NEW.amount_paid_cents := OLD.amount_paid_cents;
    end if;
    if OLD.contract_unit_cents is not null then
      NEW.contract_unit_cents := OLD.contract_unit_cents;
    end if;
  end if;
  return NEW;
end;
$fn$;

drop trigger if exists trg_batata_orders_guard_finance_cols on public.orders;
create trigger trg_batata_orders_guard_finance_cols
  before insert or update on public.orders
  for each row execute function public.batata_orders_guard_finance_cols();

-- ---------------------------------------------------------------------------
-- C7-F-013: anti-squatting idempotency FB/PS
-- ---------------------------------------------------------------------------
create or replace function public.batata_lrr_guard_idempotency_key()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
begin
  if coalesce(auth.role(), '') = 'authenticated' and TG_OP = 'INSERT' then
    if NEW.idempotency_key is not null
       and (
         NEW.idempotency_key like 'fb_cmt:%'
         or NEW.idempotency_key like 'ps_face:%'
       ) then
      NEW.idempotency_key := null;
    end if;
  end if;
  return NEW;
end;
$fn$;

drop trigger if exists trg_batata_lrr_guard_idempotency_key on public.live_reservation_requests;
create trigger trg_batata_lrr_guard_idempotency_key
  before insert on public.live_reservation_requests
  for each row execute function public.batata_lrr_guard_idempotency_key();

-- ---------------------------------------------------------------------------
-- C6-F-007: sem escritas JWT em desafios de signup
-- ---------------------------------------------------------------------------
do $$
begin
  if exists (
    select 1 from information_schema.tables
    where table_schema='public' and table_name='signup_guard_challenges'
  ) then
    execute 'revoke all on table public.signup_guard_challenges from anon, authenticated';
    execute 'grant select, insert, update, delete on table public.signup_guard_challenges to service_role';
  end if;
end $$;

notify pgrst, 'reload schema';
