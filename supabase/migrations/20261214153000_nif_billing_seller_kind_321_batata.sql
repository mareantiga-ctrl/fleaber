-- Mission 321 / FSA-123 — Buyer billing NIF + seller_kind gate (Particular|Profissional)
-- BEFORE first sale + DAC7 ack stub + Moloni job buyer fiscal snapshot.
-- NO real Moloni emit. Real fiscal docs remain GO-blocked.
-- BATATA: additive; does not remove professional verification (119.7).

-- ---------------------------------------------------------------------------
-- 1) Buyer billing on profiles (private — own row only via existing RLS)
-- ---------------------------------------------------------------------------
alter table public.profiles
  add column if not exists invoice_nif text,
  add column if not exists invoice_name text,
  add column if not exists want_invoice boolean not null default false,
  add column if not exists prefer_consumidor_final boolean not null default true,
  add column if not exists invoice_nif_country text not null default 'PT';

comment on column public.profiles.invoice_nif is
  'NIF/NIPC do comprador para faturação (privado). Vazio = consumidor final se prefer_consumidor_final.';
comment on column public.profiles.want_invoice is
  'Comprador pediu fatura com NIF no checkout/conta.';
comment on column public.profiles.prefer_consumidor_final is
  'Preferência: sem NIF (consumidor final) até pedir fatura.';

-- ---------------------------------------------------------------------------
-- 2) Order snapshot (immutable at pay — filled by trigger)
-- ---------------------------------------------------------------------------
alter table public.orders
  add column if not exists buyer_invoice_nif text,
  add column if not exists buyer_invoice_name text,
  add column if not exists buyer_want_invoice boolean not null default false,
  add column if not exists buyer_consumidor_final boolean not null default true,
  add column if not exists buyer_invoice_nif_country text;

comment on column public.orders.buyer_invoice_nif is
  'Snapshot NIF comprador na encomenda (faturação). Nunca expor em views públicas.';

-- ---------------------------------------------------------------------------
-- 3) Moloni document jobs — buyer fiscal fields (simulate only)
-- ---------------------------------------------------------------------------
alter table public.moloni_document_jobs
  add column if not exists buyer_nif text,
  add column if not exists buyer_name text,
  add column if not exists buyer_consumidor_final boolean not null default true;

-- ---------------------------------------------------------------------------
-- 4) Seller kind (mandatory before first sale)
-- ---------------------------------------------------------------------------
alter table public.seller_trade_profiles
  add column if not exists seller_kind text not null default 'undeclared',
  add column if not exists seller_kind_declared_at timestamptz,
  add column if not exists dac7_notice_ack_at timestamptz,
  add column if not exists dac7_notice_version text;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'seller_trade_profiles_seller_kind_check'
  ) then
    alter table public.seller_trade_profiles
      add constraint seller_trade_profiles_seller_kind_check
      check (seller_kind in ('undeclared', 'particular', 'professional'));
  end if;
end $$;

comment on column public.seller_trade_profiles.seller_kind is
  'Declaração obrigatória antes da 1.ª venda: particular | professional | undeclared.';
comment on column public.seller_trade_profiles.dac7_notice_ack_at is
  'Ack do aviso DAC7 (texto pendente Master/counsel). Não constitui aconselhamento jurídico.';

-- Backfill: traders → professional; other rows → particular
update public.seller_trade_profiles
set seller_kind = 'professional',
    seller_kind_declared_at = coalesce(seller_kind_declared_at, now())
where is_trader = true
  and seller_kind = 'undeclared';

update public.seller_trade_profiles
set seller_kind = 'particular',
    seller_kind_declared_at = coalesce(seller_kind_declared_at, now())
where is_trader = false
  and seller_kind = 'undeclared';

-- Grandfather: sellers with published products but no trade profile → particular
insert into public.seller_trade_profiles (
  user_id, is_trader, verification_status, seller_kind, seller_kind_declared_at
)
select distinct p.seller_id, false, 'none', 'particular', now()
from public.products p
where p.seller_id is not null
  and coalesce(p.is_draft, false) = false
  and (
    coalesce(p.list_on_marketplace, false) = true
    or coalesce(p.available_for_live, false) = true
  )
  and not exists (
    select 1 from public.seller_trade_profiles t where t.user_id = p.seller_id
  )
on conflict (user_id) do nothing;

-- ---------------------------------------------------------------------------
-- 5) can_sell — require declared kind (particular OK; professional needs verified)
-- ---------------------------------------------------------------------------
create or replace function public.seller_trade_can_sell(p_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select case
    when p_user_id is null then false
    -- Professional path (declared or legacy is_trader)
    when exists (
      select 1 from public.seller_trade_profiles t
      where t.user_id = p_user_id
        and (
          t.seller_kind = 'professional'
          or t.is_trader = true
        )
    ) then exists (
      select 1 from public.seller_trade_profiles t
      where t.user_id = p_user_id
        and t.is_trader = true
        and t.verification_status = 'verified'
    )
    -- Explicit particular
    when exists (
      select 1 from public.seller_trade_profiles t
      where t.user_id = p_user_id
        and t.seller_kind = 'particular'
    ) then true
    -- Undeclared / no row → block new sales (must declare)
    else false
  end;
$$;

comment on function public.seller_trade_can_sell(uuid) is
  '321: false se seller_kind undeclared; particular OK; professional só se verified.';

-- ---------------------------------------------------------------------------
-- 6) Declare seller kind (+ optional DAC7 ack)
-- ---------------------------------------------------------------------------
create or replace function public.seller_trade_declare_kind(
  p_kind text,
  p_dac7_ack boolean default false,
  p_dac7_version text default 'dac7-notice-v0-pending-counsel'
)
returns public.seller_trade_profiles
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_kind text := lower(btrim(coalesce(p_kind, '')));
  v_row public.seller_trade_profiles%rowtype;
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  if v_kind not in ('particular', 'professional') then
    raise exception 'invalid_seller_kind';
  end if;

  insert into public.seller_trade_profiles as t (
    user_id,
    is_trader,
    verification_status,
    seller_kind,
    seller_kind_declared_at,
    dac7_notice_ack_at,
    dac7_notice_version
  ) values (
    v_uid,
    (v_kind = 'professional'),
    case when v_kind = 'professional' then 'incomplete' else 'none' end,
    v_kind,
    now(),
    case when p_dac7_ack then now() else null end,
    case when p_dac7_ack then nullif(btrim(p_dac7_version), '') else null end
  )
  on conflict (user_id) do update set
    seller_kind = excluded.seller_kind,
    seller_kind_declared_at = now(),
    is_trader = case
      when excluded.seller_kind = 'professional' then true
      else false
    end,
    verification_status = case
      when excluded.seller_kind = 'professional'
           and t.verification_status in ('none', 'incomplete')
        then 'incomplete'
      when excluded.seller_kind = 'professional' then t.verification_status
      else 'none'
    end,
    dac7_notice_ack_at = case
      when p_dac7_ack then now()
      else t.dac7_notice_ack_at
    end,
    dac7_notice_version = case
      when p_dac7_ack then nullif(btrim(p_dac7_version), '')
      else t.dac7_notice_version
    end,
    updated_at = now()
  returning * into v_row;

  return v_row;
end;
$$;

grant execute on function public.seller_trade_declare_kind(text, boolean, text)
  to authenticated;

-- ---------------------------------------------------------------------------
-- 7) Snapshot buyer billing onto new orders
-- ---------------------------------------------------------------------------
create or replace function public.orders_snapshot_buyer_billing()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_nif text;
  v_name text;
  v_want boolean;
  v_cf boolean;
  v_country text;
begin
  if new.buyer_id is null then
    return new;
  end if;
  select p.invoice_nif, p.invoice_name, p.want_invoice,
         p.prefer_consumidor_final, p.invoice_nif_country
    into v_nif, v_name, v_want, v_cf, v_country
  from public.profiles p
  where p.id = new.buyer_id;

  if not found then
    return new;
  end if;

  -- Only fill if not already set by caller
  if new.buyer_invoice_nif is null then
    new.buyer_invoice_nif := nullif(btrim(coalesce(v_nif, '')), '');
  end if;
  if new.buyer_invoice_name is null then
    new.buyer_invoice_name := nullif(btrim(coalesce(v_name, '')), '');
  end if;
  new.buyer_want_invoice := coalesce(new.buyer_want_invoice, v_want, false);
  if new.buyer_want_invoice
     and new.buyer_invoice_nif is not null
     and length(btrim(new.buyer_invoice_nif)) > 0 then
    new.buyer_consumidor_final := false;
  else
    new.buyer_consumidor_final := coalesce(v_cf, true);
  end if;
  if new.buyer_invoice_nif_country is null then
    new.buyer_invoice_nif_country := coalesce(nullif(btrim(v_country), ''), 'PT');
  end if;
  return new;
end;
$$;

drop trigger if exists trg_orders_snapshot_buyer_billing on public.orders;
create trigger trg_orders_snapshot_buyer_billing
  before insert on public.orders
  for each row execute function public.orders_snapshot_buyer_billing();

-- ---------------------------------------------------------------------------
-- 8) Extend simulate RPC to accept buyer fiscal (optional args via overload-safe defaults)
-- Keep existing signature working: new params at end with defaults.
-- ---------------------------------------------------------------------------
create or replace function public.batata_moloni_simulate_document(
  p_company_key text,
  p_doc_type text,
  p_idempotency_key text,
  p_order_id uuid default null,
  p_payment_id text default null,
  p_lines jsonb default '[]'::jsonb,
  p_shipping_eur numeric default 0,
  p_protection_fee_eur numeric default 0,
  p_related_invoice_job_id uuid default null,
  p_buyer_user_id uuid default null,
  p_buyer_nif text default null,
  p_buyer_name text default null,
  p_buyer_consumidor_final boolean default true
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_existing public.moloni_document_jobs%rowtype;
  v_id uuid;
  v_total numeric(12,2);
  v_nif text := nullif(btrim(coalesce(p_buyer_nif, '')), '');
  v_name text := nullif(btrim(coalesce(p_buyer_name, '')), '');
  v_cf boolean := coalesce(p_buyer_consumidor_final, true);
begin
  if auth.uid() is not null
     and not public.batata_is_amazon_importer_admin() then
    raise exception 'forbidden';
  end if;

  if p_company_key is null or btrim(p_company_key) = '' then
    raise exception 'company_key_required';
  end if;
  if not exists (
    select 1 from public.moloni_companies c
    where c.company_key = p_company_key and c.is_active
  ) then
    raise exception 'unknown_or_inactive_company';
  end if;

  -- Pull from order snapshot if not provided
  if p_order_id is not null and (v_nif is null or v_name is null) then
    select
      coalesce(v_nif, o.buyer_invoice_nif),
      coalesce(v_name, o.buyer_invoice_name),
      coalesce(p_buyer_consumidor_final, o.buyer_consumidor_final, true)
      into v_nif, v_name, v_cf
    from public.orders o
    where o.id = p_order_id;
  end if;
  if v_nif is not null then
    v_cf := false;
  end if;

  select * into v_existing
  from public.moloni_document_jobs
  where company_key = p_company_key
    and idempotency_key = p_idempotency_key;
  if found then
    return jsonb_build_object(
      'ok', true,
      'deduped', true,
      'job_id', v_existing.id,
      'status', v_existing.status,
      'mode', v_existing.mode,
      'company_key', v_existing.company_key,
      'doc_type', v_existing.doc_type,
      'real_emit_blocked', true
    );
  end if;

  v_total := coalesce(p_shipping_eur, 0) + coalesce((
    select coalesce(sum((x->>'qty')::numeric * (x->>'unit_price')::numeric), 0)
    from jsonb_array_elements(coalesce(p_lines, '[]'::jsonb)) as x
  ), 0);

  insert into public.moloni_document_jobs (
    company_key, doc_type, status, mode, order_id, payment_id,
    idempotency_key, buyer_user_id, lines, shipping_eur,
    protection_fee_eur, protection_treatment, total_eur,
    related_invoice_job_id, buyer_nif, buyer_name, buyer_consumidor_final, meta
  ) values (
    p_company_key,
    p_doc_type,
    'simulated',
    'simulate',
    p_order_id,
    p_payment_id,
    p_idempotency_key,
    p_buyer_user_id,
    coalesce(p_lines, '[]'::jsonb),
    coalesce(p_shipping_eur, 0),
    coalesce(p_protection_fee_eur, 0),
    'platform_own_document',
    v_total,
    p_related_invoice_job_id,
    v_nif,
    v_name,
    v_cf,
    jsonb_build_object(
      'zip', '321-nif-seller',
      'real_emit_blocked', true,
      'iva_regime', 'pending_accountant',
      'buyer_consumidor_final', v_cf
    )
  )
  returning id into v_id;

  return jsonb_build_object(
    'ok', true,
    'deduped', false,
    'job_id', v_id,
    'status', 'simulated',
    'mode', 'simulate',
    'real_emit_blocked', true,
    'buyer_consumidor_final', v_cf
  );
end;
$$;

grant execute on function public.batata_moloni_simulate_document(
  text, text, text, uuid, text, jsonb, numeric, numeric, uuid, uuid, text, text, boolean
) to authenticated, service_role;
