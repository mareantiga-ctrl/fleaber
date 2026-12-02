-- SUPERSEDED BY ZIP228 — ver tool/reports/228-fecho/APPLY_ORDER.md
-- ZIP227 — bootstrap autónomo: tabelas ledger + expire queue + helpers.
-- PREPARADO; NÃO aplicar em PROD sem autorização (STOP SEM GO).
-- Absorve foundations 224 (CREATE TABLE / grants / imutabilidade).
-- NÃO inclui deltas 226 (record atomic / expire PI / dispute pago) — ficheiros seguintes.

-- ========== Ledger Stripe imutável ==========
create table if not exists public.batata_stripe_verified_ops (
  id uuid primary key default gen_random_uuid(),
  op_kind text not null
    check (op_kind in (
      'refund',
      'tip_settle',
      'payout_finish',
      'payout_fail',
      'checkout_expire_ok',
      'checkout_paid_skip_expire'
    )),
  stripe_object_id text not null,
  order_id uuid null,
  tip_id uuid null,
  payout_idempotency_key text null,
  attempt_id uuid null,
  amount_cents integer null,
  stripe_livemode boolean null,
  source text not null default 'edge_stripe_api'
    check (source in ('edge_stripe_api', 'stripe_webhook', 'edge_reconcile')),
  payload jsonb not null default '{}'::jsonb,
  verified_at timestamptz not null default timezone('utc', now()),
  constraint batata_stripe_verified_ops_object_chk
    check (length(trim(stripe_object_id)) >= 3)
);

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'batata_stripe_verified_ops_amount_chk'
  ) then
    alter table public.batata_stripe_verified_ops
      add constraint batata_stripe_verified_ops_amount_chk
      check (
        (op_kind in ('checkout_expire_ok', 'checkout_paid_skip_expire', 'payout_fail')
          and (amount_cents is null or amount_cents >= 0))
        or (op_kind in ('refund', 'tip_settle', 'payout_finish')
          and amount_cents is not null and amount_cents > 0)
      );
  end if;
exception when others then
  raise notice 'amount_chk: %', sqlerrm;
end $$;

alter table public.batata_stripe_verified_ops
  add column if not exists stripe_livemode boolean null;

create unique index if not exists uq_batata_stripe_verified_ops_kind_object
  on public.batata_stripe_verified_ops (op_kind, stripe_object_id);

alter table public.batata_stripe_verified_ops enable row level security;

revoke all on table public.batata_stripe_verified_ops from public, anon, authenticated;
grant select, insert on table public.batata_stripe_verified_ops to service_role;

drop policy if exists batata_stripe_verified_ops_service_all on public.batata_stripe_verified_ops;
drop policy if exists batata_stripe_verified_ops_service_insert on public.batata_stripe_verified_ops;
drop policy if exists batata_stripe_verified_ops_service_select on public.batata_stripe_verified_ops;

create policy batata_stripe_verified_ops_service_select
  on public.batata_stripe_verified_ops
  for select to service_role
  using (true);

create policy batata_stripe_verified_ops_service_insert
  on public.batata_stripe_verified_ops
  for insert to service_role
  with check (true);

create or replace function public.batata_stripe_verified_ops_immutable()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  raise exception 'batata_stripe_verified_ops_immutable' using errcode = '42501';
end;
$function$;

drop trigger if exists trg_batata_stripe_verified_ops_no_update
  on public.batata_stripe_verified_ops;
create trigger trg_batata_stripe_verified_ops_no_update
  before update or delete on public.batata_stripe_verified_ops
  for each row execute function public.batata_stripe_verified_ops_immutable();

create or replace function public.batata_stripe_has_verified_op(
  p_op_kind text,
  p_stripe_object_id text,
  p_order_id uuid default null,
  p_tip_id uuid default null,
  p_amount_cents integer default null,
  p_payout_key text default null,
  p_attempt_id uuid default null
)
returns boolean
language plpgsql
stable
security definer
set search_path to 'public'
as $function$
declare
  v_obj text := nullif(trim(coalesce(p_stripe_object_id, '')), '');
  v_need_amount boolean;
begin
  if v_obj is null or p_op_kind is null then
    return false;
  end if;

  v_need_amount := p_op_kind in ('refund', 'tip_settle', 'payout_finish');
  if v_need_amount and (p_amount_cents is null or p_amount_cents <= 0) then
    return false;
  end if;

  return exists (
    select 1
    from public.batata_stripe_verified_ops v
    where v.op_kind = p_op_kind
      and v.stripe_object_id = v_obj
      and v.order_id is not distinct from p_order_id
      and v.tip_id is not distinct from p_tip_id
      and v.attempt_id is not distinct from p_attempt_id
      and v.payout_idempotency_key is not distinct from nullif(trim(coalesce(p_payout_key, '')), '')
      and (
        case when v_need_amount then v.amount_cents = p_amount_cents
             else v.amount_cents is not distinct from p_amount_cents
        end
      )
  );
end;
$function$;

revoke all on function public.batata_stripe_has_verified_op(
  text, text, uuid, uuid, integer, text, uuid
) from public, anon, authenticated;
grant execute on function public.batata_stripe_has_verified_op(
  text, text, uuid, uuid, integer, text, uuid
) to service_role;

-- ========== Expire queue ==========
create table if not exists public.commerce_checkout_expire_queue (
  attempt_id uuid primary key
    references public.commerce_checkout_attempts (id) on delete cascade,
  reason text not null default 'expired',
  enqueued_at timestamptz not null default timezone('utc', now()),
  processed_at timestamptz null,
  stripe_status text null,
  result jsonb null,
  attempt_count integer not null default 0,
  last_error text null,
  next_retry_at timestamptz null,
  locked_at timestamptz null,
  lock_token uuid null
);

alter table public.commerce_checkout_expire_queue
  add column if not exists attempt_count integer not null default 0;
alter table public.commerce_checkout_expire_queue
  add column if not exists last_error text null;
alter table public.commerce_checkout_expire_queue
  add column if not exists next_retry_at timestamptz null;
alter table public.commerce_checkout_expire_queue
  add column if not exists locked_at timestamptz null;
alter table public.commerce_checkout_expire_queue
  add column if not exists lock_token uuid null;

revoke all on table public.commerce_checkout_expire_queue from public, anon, authenticated;
grant select, insert, update, delete on table public.commerce_checkout_expire_queue to service_role;
alter table public.commerce_checkout_expire_queue enable row level security;

create or replace function public.batata_stripe_expire_status_is_terminal_safe(p_status text)
returns boolean
language sql
immutable
as $function$
  select lower(trim(coalesce(p_status, ''))) in (
    'session_expired',
    'pi_canceled',
    'no_stripe_objects'
  );
$function$;

revoke all on function public.batata_stripe_expire_status_is_terminal_safe(text)
  from public, anon, authenticated;
grant execute on function public.batata_stripe_expire_status_is_terminal_safe(text)
  to service_role;

-- ========== Payout ledger: colunas de reconcile (status textual livre em PROD) ==========
do $$
begin
  if to_regclass('public.wallet_payout_ledger') is not null then
    alter table public.wallet_payout_ledger
      add column if not exists reconcile_reason text null;
    alter table public.wallet_payout_ledger
      add column if not exists reconcile_marked_at timestamptz null;
  end if;
exception when others then
  raise notice 'wallet_payout_ledger reconcile cols: %', sqlerrm;
end $$;

notify pgrst, 'reload schema';
