-- Mission 321 — Owner QA allowlist (removable before commercial launch)
-- BATATA: do NOT globally disable validations.
-- Exceptions ONLY for rows in qa_authorized_accounts (enabled=true).
-- mareta (maretasolitaria / REAL) MUST NOT be inserted here.
-- Stripe TEST · DPD OFF · real fiscal emit OFF.

-- ---------------------------------------------------------------------------
-- 1) Allowlist table (backend-controlled)
-- ---------------------------------------------------------------------------
create table if not exists public.qa_authorized_accounts (
  user_id uuid primary key references auth.users (id) on delete cascade,
  label text not null,
  intended_seller_kind text not null
    check (intended_seller_kind in ('particular', 'professional', 'buyer_only')),
  scenario text not null default 'ready'
    check (scenario in (
      'ready',              -- can buy+sell per kind rules (QA-softened)
      'pro_pending',        -- Pro declared but KYC pending (sell blocked — restriction demo)
      'buyer_only'          -- buy OK, sell blocked
    )),
  bypass_seller_undeclared boolean not null default true,
  bypass_pro_kyc boolean not null default true,
  bypass_buyer_nif_required boolean not null default true,
  enabled boolean not null default true,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.qa_authorized_accounts is
  'Owner QA accounts only. Removable before commercial launch. Never put REAL mareta here. Validations stay global; can_sell/NIF soft-gates check this table.';

alter table public.qa_authorized_accounts enable row level security;
alter table public.qa_authorized_accounts force row level security;

-- No client writes; authenticated may read own row (transparency)
drop policy if exists qa_authorized_accounts_select_own on public.qa_authorized_accounts;
create policy qa_authorized_accounts_select_own
  on public.qa_authorized_accounts for select
  to authenticated
  using (user_id = auth.uid());

revoke all on table public.qa_authorized_accounts from public, anon;
grant select on table public.qa_authorized_accounts to authenticated;
grant all on table public.qa_authorized_accounts to service_role;

create or replace function public.batata_is_qa_account(p_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.qa_authorized_accounts q
    where q.user_id = p_user_id
      and q.enabled = true
  );
$$;

revoke all on function public.batata_is_qa_account(uuid) from public, anon;
grant execute on function public.batata_is_qa_account(uuid) to authenticated, service_role;

comment on function public.batata_is_qa_account(uuid) is
  'True only for enabled qa_authorized_accounts. REAL mareta must never qualify.';

-- ---------------------------------------------------------------------------
-- 2) can_sell — global rules + QA exceptions (no global disable)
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

    -- QA: buyer_only / pro_pending scenarios keep sell blocked
    when exists (
      select 1 from public.qa_authorized_accounts q
      where q.user_id = p_user_id and q.enabled and q.scenario in ('buyer_only', 'pro_pending')
    ) then false

    -- QA ready: particular → sell; professional → sell if verified OR bypass_pro_kyc
    when exists (
      select 1 from public.qa_authorized_accounts q
      where q.user_id = p_user_id and q.enabled and q.scenario = 'ready'
    ) then exists (
      select 1
      from public.seller_trade_profiles t
      join public.qa_authorized_accounts q on q.user_id = t.user_id and q.enabled
      where t.user_id = p_user_id
        and (
          (t.seller_kind = 'particular')
          or (
            t.seller_kind = 'professional'
            and (
              t.verification_status = 'verified'
              or q.bypass_pro_kyc = true
            )
          )
          or (
            -- undeclared but QA bypass_seller_undeclared (temporary until regularize)
            t.seller_kind = 'undeclared'
            and q.bypass_seller_undeclared = true
            and q.intended_seller_kind in ('particular', 'professional')
          )
        )
    )

    -- Production path (unchanged L4/L5)
    when exists (
      select 1 from public.seller_trade_profiles t
      where t.user_id = p_user_id and t.seller_kind = 'professional'
    ) then exists (
      select 1 from public.seller_trade_profiles t
      where t.user_id = p_user_id
        and t.seller_kind = 'professional'
        and t.is_trader = true
        and t.verification_status = 'verified'
    )
    when exists (
      select 1 from public.seller_trade_profiles t
      where t.user_id = p_user_id and t.seller_kind = 'particular'
    ) then true
    else false
  end;
$$;

comment on function public.seller_trade_can_sell(uuid) is
  'L4/L5 + QA allowlist exceptions. Global validations remain; only enabled qa_authorized_accounts soften gates.';

-- ---------------------------------------------------------------------------
-- 3) Seed the 12 Owner QA accounts (EXCLUDE mareta REAL)
-- mareta = dfa9ffb9-80d5-4f31-8fff-d96484aed9da (maretasolitaria@gmail.com) — NOT listed
-- ---------------------------------------------------------------------------
insert into public.qa_authorized_accounts (
  user_id, label, intended_seller_kind, scenario,
  bypass_seller_undeclared, bypass_pro_kyc, bypass_buyer_nif_required, notes
) values
  ('5daa663e-f80a-446a-9764-8652eea75737', 'C3 Vendedor A', 'particular', 'ready', true, true, true, 'QA C3 seller A'),
  ('67e638e1-eab4-4f75-b5fb-521360e604e3', 'C3 Vendedor B', 'particular', 'ready', true, true, true, 'QA C3 seller B'),
  ('06ed6f36-acfb-4c36-a3cf-d77a0eeeb451', 'H10 teste completo', 'particular', 'ready', true, true, true, 'QA H10'),
  ('08c9dca8-3707-4ee5-9f43-b33293085d6a', 'Mariana prod (QA pool)', 'professional', 'ready', true, true, true, 'In 12 QA pool; NOT mareta REAL'),
  ('14f85789-7f50-4aa5-87b9-60f61b8d67cf', 'QA1198 Particular', 'particular', 'ready', true, false, true, 'Particular scenario'),
  ('52b81603-190b-417b-bc42-462852deed50', 'QA1198 Pendente', 'professional', 'pro_pending', true, false, true, 'Restriction demo: Pro KYC pending → sell blocked'),
  ('d37439d1-1fcc-4af3-8660-5defe8d63ba5', 'QA1198 Profissional', 'professional', 'ready', true, true, true, 'Professional ready (QA KYC soft)'),
  ('3dfa4b93-e25b-4d09-bfca-f32b526f2cdd', 'QA276 Comprador 2', 'buyer_only', 'buyer_only', false, false, true, 'Buyer-only restriction'),
  ('838c3a00-c55a-4bb8-9256-07dec4ac9626', 'QA276 Vendedor 1', 'particular', 'ready', true, true, true, 'QA276 seller 1'),
  ('d7d625ac-5c7f-436a-85ce-4236dd278f08', 'QA276 Vendedor 2', 'particular', 'ready', true, true, true, 'QA276 seller 2'),
  ('a678e7cc-32c6-4bd9-b308-9df7228e9347', 'Claudia Monteiro QA', 'particular', 'ready', true, true, true, 'Owner QA pool'),
  ('ee7dbdb2-d2e1-4538-800f-7546d72f064a', 'Vendedora prod teste', 'particular', 'ready', true, true, true, 'QA vendedora-prod')
on conflict (user_id) do update set
  label = excluded.label,
  intended_seller_kind = excluded.intended_seller_kind,
  scenario = excluded.scenario,
  bypass_seller_undeclared = excluded.bypass_seller_undeclared,
  bypass_pro_kyc = excluded.bypass_pro_kyc,
  bypass_buyer_nif_required = excluded.bypass_buyer_nif_required,
  enabled = true,
  notes = excluded.notes,
  updated_at = now();

-- Safety: never allow mareta REAL on allowlist
delete from public.qa_authorized_accounts
where user_id = 'dfa9ffb9-80d5-4f31-8fff-d96484aed9da';

-- ---------------------------------------------------------------------------
-- 4) Regularize seller_kind for QA (fictitious declare + DAC7 ack)
-- pro_pending keeps incomplete verification; ready Pro → verified (QA only)
-- ---------------------------------------------------------------------------
update public.seller_trade_profiles t
set
  seller_kind = case q.intended_seller_kind
    when 'buyer_only' then 'undeclared'
    else q.intended_seller_kind
  end,
  seller_kind_declared_at = case
    when q.intended_seller_kind = 'buyer_only' then null
    else coalesce(t.seller_kind_declared_at, now())
  end,
  dac7_notice_ack_at = case
    when q.intended_seller_kind = 'buyer_only' then t.dac7_notice_ack_at
    else coalesce(t.dac7_notice_ack_at, now())
  end,
  dac7_notice_version = case
    when q.intended_seller_kind = 'buyer_only' then t.dac7_notice_version
    else coalesce(t.dac7_notice_version, 'dac7-notice-v1-owner-2026-12-14')
  end,
  is_trader = (q.intended_seller_kind = 'professional'),
  verification_status = case
    when q.scenario = 'pro_pending' then 'pending'
    when q.intended_seller_kind = 'professional' and q.scenario = 'ready' then 'verified'
    when q.intended_seller_kind = 'particular' then 'none'
    else t.verification_status
  end,
  updated_at = now()
from public.qa_authorized_accounts q
where q.user_id = t.user_id
  and q.enabled = true;

-- Ensure mareta REAL stays untouched / no QA row (already deleted)
-- If mareta later gets a trade profile, she remains under full L4/L5.
