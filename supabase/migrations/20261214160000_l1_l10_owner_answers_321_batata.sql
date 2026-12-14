-- Mission 321 / FSA-123 — Owner+Master L1–L10 ANSWERS (2026-12-14)
-- BATATA: no real Moloni emit; Stripe TEST; DPD OFF; NO-GO.
-- L5: undo auto seller_kind backfill — require explicit declaration + DAC7 ack.

-- ---------------------------------------------------------------------------
-- L5 — Reset auto-declared kinds (no DAC7 ack = never consciously declared)
-- ---------------------------------------------------------------------------
update public.seller_trade_profiles
set seller_kind = 'undeclared',
    seller_kind_declared_at = null
where dac7_notice_ack_at is null
  and seller_kind in ('particular', 'professional');

comment on column public.seller_trade_profiles.seller_kind is
  'L4/L5: mandatory declaration, no preselect. undeclared until seller chooses. Existing orders stay accessible; new sales blocked until declared.';

-- ---------------------------------------------------------------------------
-- L4/L5 — can_sell: undeclared always false (ignore legacy is_trader alone)
-- Pro: verified only; Particular: declared OK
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
    when exists (
      select 1 from public.seller_trade_profiles t
      where t.user_id = p_user_id
        and t.seller_kind = 'professional'
    ) then exists (
      select 1 from public.seller_trade_profiles t
      where t.user_id = p_user_id
        and t.seller_kind = 'professional'
        and t.is_trader = true
        and t.verification_status = 'verified'
    )
    when exists (
      select 1 from public.seller_trade_profiles t
      where t.user_id = p_user_id
        and t.seller_kind = 'particular'
    ) then true
    else false
  end;
$$;

comment on function public.seller_trade_can_sell(uuid) is
  'L4/L5: undeclared=false; particular=true; professional only if verified (badge after validation).';

-- ---------------------------------------------------------------------------
-- L3 — DAC7 notice version (thresholds in app copy; ack before first sale)
-- ---------------------------------------------------------------------------
-- declare_kind default version bumped in function below

create or replace function public.seller_trade_declare_kind(
  p_kind text,
  p_dac7_ack boolean default false,
  p_dac7_version text default 'dac7-notice-v1-owner-2026-12-14'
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
  if coalesce(p_dac7_ack, false) is not true then
    raise exception 'dac7_ack_required';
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
    now(),
    nullif(btrim(p_dac7_version), '')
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
    dac7_notice_ack_at = now(),
    dac7_notice_version = nullif(btrim(p_dac7_version), ''),
    updated_at = now()
  returning * into v_row;

  return v_row;
end;
$$;

comment on function public.seller_trade_declare_kind(text, boolean, text) is
  'L3/L4: declare Particular|Pro + mandatory DAC7 ack (v1 Owner thresholds).';

-- ---------------------------------------------------------------------------
-- L2 — Buyer IVA taxable person (NIF required when true or when wants invoice)
-- ---------------------------------------------------------------------------
alter table public.profiles
  add column if not exists is_iva_taxable_person boolean not null default false;

comment on column public.profiles.is_iva_taxable_person is
  'L2: when true, buyer NIF required (sujeito passivo IVA). Otherwise NIF optional; consumidor final allowed.';

alter table public.orders
  add column if not exists buyer_is_iva_taxable_person boolean not null default false;

-- Snapshot trigger: also copy is_iva_taxable_person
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
  v_iva boolean;
begin
  if new.buyer_id is null then
    return new;
  end if;

  select p.invoice_nif, p.invoice_name, p.want_invoice,
         p.prefer_consumidor_final, p.invoice_nif_country,
         p.is_iva_taxable_person
  into v_nif, v_name, v_want, v_cf, v_country, v_iva
  from public.profiles p
  where p.id = new.buyer_id;

  if new.buyer_invoice_nif is null then
    new.buyer_invoice_nif := nullif(btrim(coalesce(v_nif, '')), '');
  end if;
  if new.buyer_invoice_name is null then
    new.buyer_invoice_name := nullif(btrim(coalesce(v_name, '')), '');
  end if;
  if new.buyer_invoice_nif_country is null then
    new.buyer_invoice_nif_country := coalesce(nullif(btrim(v_country), ''), 'PT');
  end if;

  new.buyer_is_iva_taxable_person := coalesce(v_iva, false);

  if coalesce(v_want, false)
     and new.buyer_invoice_nif is not null
     and length(btrim(new.buyer_invoice_nif)) > 0 then
    new.buyer_consumidor_final := false;
  elsif coalesce(v_iva, false) then
    new.buyer_consumidor_final := false;
  else
    new.buyer_consumidor_final := coalesce(v_cf, true);
  end if;

  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- L1 / L6 / L7 — Platform fiscal config (parametrizable; real emit still blocked)
-- ---------------------------------------------------------------------------
create table if not exists public.platform_fiscal_config (
  id text primary key default 'mare_antiga_pt',
  issuer_name text not null default 'Mare Antiga',
  iva_rate_national_pt numeric(5,4) not null default 0.2300,
  iva_included_in_displayed_prices boolean not null default true,
  protection_line_label text not null default 'Proteção Fleaber',
  postage_line_label text not null default 'Portes DPD',
  dpd_contract_holder text not null default 'Mare Antiga',
  fiscal_retention_years int not null default 10,
  real_emit_allowed boolean not null default false,
  notes text,
  updated_at timestamptz not null default now()
);

insert into public.platform_fiscal_config (id, notes)
values (
  'mare_antiga_pt',
  'L1 MIXED: Mare Antiga Moloni = Proteção + DPD postage only. Seller goods = seller own system (optional attach). L7: 23% IVA included in displayed Proteção/portes PT continental — do not raise buyer prices. Real emit blocked until fiscal config validated.'
)
on conflict (id) do update set
  notes = excluded.notes,
  updated_at = now();

alter table public.platform_fiscal_config enable row level security;

drop policy if exists platform_fiscal_config_select_auth on public.platform_fiscal_config;
create policy platform_fiscal_config_select_auth
  on public.platform_fiscal_config for select
  to authenticated
  using (true);

-- L1: optional seller-owned invoice URL on order (Pro attach; never force Moloni on sellers)
alter table public.orders
  add column if not exists seller_own_invoice_url text,
  add column if not exists seller_own_invoice_attached_at timestamptz;

comment on column public.orders.seller_own_invoice_url is
  'L1: optional Pro seller invoice (own system). Platform does not force Moloni on sellers.';

-- ---------------------------------------------------------------------------
-- L6/L7 — enrich simulate meta with line split + IVA accounting (no real emit)
-- ---------------------------------------------------------------------------
create or replace function public.batata_moloni_simulate_document(
  p_order_id uuid,
  p_doc_type text default 'invoice',
  p_protection_cents int default null,
  p_postage_cents int default null,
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
  v_uid uuid := auth.uid();
  v_existing public.moloni_document_jobs%rowtype;
  v_company_id uuid;
  v_job_id uuid;
  v_nif text;
  v_name text;
  v_cf boolean := coalesce(p_buyer_consumidor_final, true);
  v_prot int := coalesce(p_protection_cents, 0);
  v_post int := coalesce(p_postage_cents, 0);
  v_iva numeric(5,4);
  v_prot_net numeric;
  v_prot_iva numeric;
  v_post_net numeric;
  v_post_iva numeric;
  v_meta jsonb;
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;

  select id into v_company_id
  from public.moloni_companies c
  where c.company_key = 'mare_antiga'
     or c.nif = '518775364'
  order by c.created_at asc nulls last
  limit 1;

  select iva_rate_national_pt into v_iva
  from public.platform_fiscal_config
  where id = 'mare_antiga_pt';
  v_iva := coalesce(v_iva, 0.2300);

  -- IVA included in displayed amounts (L7): split gross → net + IVA
  if v_prot > 0 then
    v_prot_net := round((v_prot::numeric / 100.0) / (1 + v_iva), 2);
    v_prot_iva := round((v_prot::numeric / 100.0) - v_prot_net, 2);
  else
    v_prot_net := 0; v_prot_iva := 0;
  end if;
  if v_post > 0 then
    v_post_net := round((v_post::numeric / 100.0) / (1 + v_iva), 2);
    v_post_iva := round((v_post::numeric / 100.0) - v_post_net, 2);
  else
    v_post_net := 0; v_post_iva := 0;
  end if;

  select * into v_existing
  from public.moloni_document_jobs
  where order_id = p_order_id
    and doc_type = p_doc_type
    and status in ('simulated', 'queued', 'emitted')
  order by created_at desc
  limit 1;

  if found and v_existing.status = 'emitted' then
    return jsonb_build_object(
      'ok', false,
      'reason', 'already_emitted',
      'job_id', v_existing.id,
      'emitted_real_blocked', true
    );
  end if;

  select coalesce(nullif(btrim(p_buyer_nif), ''), o.buyer_invoice_nif),
         coalesce(nullif(btrim(p_buyer_name), ''), o.buyer_invoice_name),
         coalesce(p_buyer_consumidor_final, o.buyer_consumidor_final, true)
  into v_nif, v_name, v_cf
  from public.orders o
  where o.id = p_order_id;

  v_meta := jsonb_build_object(
    'mode', 'simulate',
    'emitted_real_blocked', true,
    'l1_issuer', 'mare_antiga_platform_services_only',
    'l6_lines', jsonb_build_array(
      case when v_prot > 0 then jsonb_build_object(
        'code', 'protecao_fleaber',
        'label', 'Proteção Fleaber',
        'gross_cents', v_prot,
        'net_eur', v_prot_net,
        'iva_eur', v_prot_iva
      ) else null end,
      case when v_post > 0 then jsonb_build_object(
        'code', 'portes_dpd',
        'label', 'Portes DPD',
        'gross_cents', v_post,
        'net_eur', v_post_net,
        'iva_eur', v_post_iva,
        'contract_holder', 'Mare Antiga'
      ) else null end
    ),
    'l7_iva', jsonb_build_object(
      'rate', v_iva,
      'included_in_displayed_prices', true,
      'do_not_raise_buyer_prices', true
    ),
    'buyer_nif', v_nif,
    'buyer_name', v_name,
    'buyer_consumidor_final', v_cf,
    'accounting_split', jsonb_build_object(
      'platform_own_net_eur', v_prot_net + v_post_net,
      'platform_iva_eur', v_prot_iva + v_post_iva,
      'seller_goods', 'seller_own_system_not_moloni_platform'
    )
  );
  -- strip nulls from lines
  v_meta := jsonb_set(
    v_meta,
    '{l6_lines}',
    coalesce(
      (select jsonb_agg(x) from jsonb_array_elements(v_meta->'l6_lines') t(x) where x is not null and x != 'null'::jsonb),
      '[]'::jsonb
    )
  );

  insert into public.moloni_document_jobs (
    company_id, order_id, doc_type, status,
    related_invoice_job_id, buyer_nif, buyer_name, buyer_consumidor_final, meta
  ) values (
    v_company_id, p_order_id, p_doc_type, 'simulated',
    null, v_nif, v_name, v_cf, v_meta
  )
  returning id into v_job_id;

  return jsonb_build_object(
    'ok', true,
    'job_id', v_job_id,
    'mode', 'simulate',
    'emitted_real_blocked', true,
    'meta', v_meta
  );
end;
$$;

grant execute on function public.batata_moloni_simulate_document(
  uuid, text, int, int, text, text, boolean
) to authenticated;

-- L9 retention note on order fiscal snapshot columns
comment on column public.orders.buyer_invoice_nif is
  'L9: fiscal snapshot — keep ~10 civil years PT. Profile NIF changes must NOT alter this.';
