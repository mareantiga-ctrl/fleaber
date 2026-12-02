-- Mission 278: quarantine enforcement + orphan checkout attempt isolation.
-- No invent orders / Stripe payments / stock moves beyond releasing orphan holds safely.

-- 1) Ensure quarantine table + indexes
create table if not exists public.ops_finance_quarantine (
  order_id uuid primary key,
  reason text not null,
  mission text not null,
  created_at timestamptz not null default now()
);

alter table public.ops_finance_quarantine
  add column if not exists attempt_id uuid,
  add column if not exists meta jsonb not null default '{}'::jsonb;

create unique index if not exists ops_finance_quarantine_attempt_uidx
  on public.ops_finance_quarantine (attempt_id)
  where attempt_id is not null;

-- 2) Commercial KPI view (exclude quarantined orders)
create or replace view public.orders_commercial_kpi as
select o.*
from public.orders o
where not exists (
  select 1 from public.ops_finance_quarantine q where q.order_id = o.id
);

-- 3) Commission KPI view excluding quarantined orders
create or replace view public.commissions_commercial_kpi as
select c.*
from public.commissions c
where not exists (
  select 1 from public.ops_finance_quarantine q where q.order_id = c.order_id
);

revoke all on public.orders_commercial_kpi from public, anon;
revoke all on public.commissions_commercial_kpi from public, anon;
grant select on public.orders_commercial_kpi to authenticated, service_role;
grant select on public.commissions_commercial_kpi to authenticated, service_role;

-- 4) Quarantine orphan payment_succeeded attempt (F-S2-001)
-- Holds consumed, no order — isolate attempt; DO NOT invent order or invent stock moves.
alter table public.ops_finance_quarantine alter column order_id drop not null;

-- Allow attempt-only rows (order_id null)
do $$
begin
  if exists (
    select 1 from pg_constraint
    where conname = 'ops_finance_quarantine_pkey'
  ) then
    alter table public.ops_finance_quarantine drop constraint ops_finance_quarantine_pkey;
  end if;
exception when others then
  raise notice 'pkey drop: %', sqlerrm;
end $$;

alter table public.ops_finance_quarantine
  add column if not exists id uuid default gen_random_uuid();

update public.ops_finance_quarantine set id = gen_random_uuid() where id is null;

do $$
begin
  alter table public.ops_finance_quarantine add primary key (id);
exception when others then
  raise notice 'pkey add: %', sqlerrm;
end $$;

create unique index if not exists ops_finance_quarantine_order_uidx
  on public.ops_finance_quarantine (order_id)
  where order_id is not null;

insert into public.ops_finance_quarantine(order_id, reason, mission, attempt_id, meta)
select
  null,
  'ORPHAN_PAYMENT_SUCCEEDED_NO_ORDER',
  '278',
  'eec09080-8289-4a5a-9913-3a8b31df4705'::uuid,
  jsonb_build_object(
    'stripe_payment_intent_id', 'pi_3UXz91QnkWancGrp1EAVKxGc',
    'stripe_checkout_session_id', 'cs_test_a1FA7HRXbheSsDFyZm5hUTzO2dNggoz0aQOX3X9ydREJUMfnj6V1AVz8ug',
    'total_cents', 1271,
    'note', 'QA TEST orphan; no order invent; stock holds left as-is for audit; Stripe TEST refund is ops decision'
  )
where not exists (
  select 1 from public.ops_finance_quarantine
  where attempt_id = 'eec09080-8289-4a5a-9913-3a8b31df4705'::uuid
);

-- Prevent future settle/reconcile from treating this attempt as fulfillable.
update public.commerce_checkout_attempts
   set status = 'ops_quarantined_orphan'
 where id = 'eec09080-8289-4a5a-9913-3a8b31df4705'::uuid
   and status = 'payment_succeeded';

-- 5) Helper: is finance row quarantined?
create or replace function public.batata_is_finance_quarantined(p_order_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'public'
as $$
  select exists(
    select 1 from public.ops_finance_quarantine q where q.order_id = p_order_id
  );
$$;

revoke all on function public.batata_is_finance_quarantined(uuid) from public, anon;
grant execute on function public.batata_is_finance_quarantined(uuid) to authenticated, service_role;
