-- SUPERSEDED BY ZIP228 — ver tool/reports/228-fecho/APPLY_ORDER.md
-- ZIP224 — ledger Stripe imutável + match exacto (sem NULL em montantes).
-- PREPARADO; NÃO aplicar em PROD sem autorização.
-- Supersede 20261111200000 / 201000 (provas mutáveis / amount NULL).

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

-- Montantes obrigatórios para ops financeiras (NULL proibido).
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
-- Só INSERT + SELECT — sem UPDATE/DELETE (imutável).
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

-- Bloquear UPDATE/DELETE mesmo via SECURITY DEFINER interno.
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

-- Insert-only: conflito exacto = idempotente; divergência = erro (nunca UPDATE).
create or replace function public.batata_stripe_record_verified_op(
  p_op_kind text,
  p_stripe_object_id text,
  p_order_id uuid default null,
  p_tip_id uuid default null,
  p_payout_idempotency_key text default null,
  p_attempt_id uuid default null,
  p_amount_cents integer default null,
  p_source text default 'edge_stripe_api',
  p_payload jsonb default '{}'::jsonb,
  p_stripe_livemode boolean default null
)
returns uuid
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_role text := coalesce(auth.role(), '');
  v_id uuid;
  v_obj text := nullif(trim(coalesce(p_stripe_object_id, '')), '');
  v_existing public.batata_stripe_verified_ops%rowtype;
  v_payout_key text := nullif(trim(coalesce(p_payout_idempotency_key, '')), '');
begin
  if v_role is distinct from 'service_role' then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if v_obj is null or p_op_kind is null then
    raise exception 'invalid_args' using errcode = '22023';
  end if;

  -- Ops financeiras: montante obrigatório (NULL rejeitado).
  if p_op_kind in ('refund', 'tip_settle', 'payout_finish') then
    if p_amount_cents is null or p_amount_cents <= 0 then
      raise exception 'amount_cents_required' using errcode = '22023';
    end if;
  end if;

  select * into v_existing
  from public.batata_stripe_verified_ops
  where op_kind = p_op_kind and stripe_object_id = v_obj;

  if found then
    -- Idempotência só se TODOS os campos financeiros coincidirem exactamente.
    if v_existing.order_id is distinct from p_order_id
       or v_existing.tip_id is distinct from p_tip_id
       or v_existing.attempt_id is distinct from p_attempt_id
       or v_existing.payout_idempotency_key is distinct from v_payout_key
       or v_existing.amount_cents is distinct from p_amount_cents
       or v_existing.stripe_livemode is distinct from p_stripe_livemode
    then
      raise exception 'verified_op_conflict' using errcode = '23505';
    end if;
    return v_existing.id;
  end if;

  insert into public.batata_stripe_verified_ops (
    op_kind, stripe_object_id, order_id, tip_id, payout_idempotency_key,
    attempt_id, amount_cents, stripe_livemode, source, payload
  ) values (
    p_op_kind, v_obj, p_order_id, p_tip_id, v_payout_key,
    p_attempt_id, p_amount_cents, p_stripe_livemode,
    coalesce(nullif(trim(p_source), ''), 'edge_stripe_api'),
    coalesce(p_payload, '{}'::jsonb)
  )
  returning id into v_id;

  return v_id;
end;
$function$;

revoke all on function public.batata_stripe_record_verified_op(
  text, text, uuid, uuid, text, uuid, integer, text, jsonb, boolean
) from public, anon, authenticated;
grant execute on function public.batata_stripe_record_verified_op(
  text, text, uuid, uuid, text, uuid, integer, text, jsonb, boolean
) to service_role;

-- Drop overload antigo 9-arg se existir (evitar chamadas sem livemode / ambiguidades).
do $$
begin
  execute 'drop function if exists public.batata_stripe_record_verified_op(text, text, uuid, uuid, text, uuid, integer, text, jsonb)';
exception when others then
  raise notice 'drop old record_verified_op: %', sqlerrm;
end $$;

-- Match exacto: amount NUNCA opcional para ops com dinheiro.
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

-- Refund: amount obrigatório + prova exacta.
create or replace function public.batata_finalize_stripe_order_refund(
  p_order_id uuid,
  p_refund_id text,
  p_payment_intent_id text default null,
  p_session_id text default null,
  p_amount_cents integer default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_role text := coalesce(auth.role(), '');
  v_order public.orders%rowtype;
  v_status text;
  v_terminal text;
  v_refund text := nullif(trim(coalesce(p_refund_id, '')), '');
begin
  if v_role is distinct from 'service_role' then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if p_order_id is null or v_refund is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_args');
  end if;
  if p_amount_cents is null or p_amount_cents <= 0 then
    return jsonb_build_object('ok', false, 'error', 'amount_cents_required');
  end if;
  if v_refund !~ '^re_[A-Za-z0-9]+' then
    return jsonb_build_object('ok', false, 'error', 'invalid_refund_id_format');
  end if;

  if not public.batata_stripe_has_verified_op(
    'refund', v_refund, p_order_id, null, p_amount_cents, null, null
  ) then
    return jsonb_build_object('ok', false, 'error', 'stripe_refund_not_verified');
  end if;

  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'order_not_found');
  end if;

  if nullif(trim(coalesce(p_payment_intent_id, '')), '') is not null
     and nullif(trim(coalesce(v_order.stripe_payment_intent_id, '')), '') is not null
     and trim(p_payment_intent_id) is distinct from trim(v_order.stripe_payment_intent_id)
  then
    return jsonb_build_object('ok', false, 'error', 'payment_intent_mismatch');
  end if;

  v_status := lower(trim(coalesce(v_order.status, '')));
  v_terminal := case when v_status = 'devolvida' then 'devolvida' else 'cancelado' end;

  if nullif(trim(coalesce(v_order.stripe_refund_id, '')), '') is not null then
    if v_order.stripe_refund_id is distinct from v_refund then
      return jsonb_build_object('ok', false, 'error', 'refund_id_mismatch');
    end if;
    return jsonb_build_object(
      'ok', true, 'idempotent', true, 'already_refunded', true,
      'refund_id', v_order.stripe_refund_id, 'status', v_terminal
    );
  end if;

  update public.orders
  set
    stripe_refund_id = v_refund,
    stripe_refunded_at = coalesce(stripe_refunded_at, now()),
    stripe_payment_intent_id = coalesce(
      nullif(trim(coalesce(p_payment_intent_id, '')), ''),
      stripe_payment_intent_id
    ),
    stripe_checkout_session_id = coalesce(
      nullif(trim(coalesce(p_session_id, '')), ''),
      stripe_checkout_session_id
    ),
    amount_paid_cents = coalesce(amount_paid_cents, p_amount_cents),
    status = v_terminal
  where id = p_order_id;

  return jsonb_build_object(
    'ok', true, 'idempotent', false, 'already_refunded', false,
    'refund_id', v_refund, 'status', v_terminal
  );
end;
$function$;

revoke all on function public.batata_finalize_stripe_order_refund(uuid, text, text, text, integer)
  from public, anon, authenticated;
grant execute on function public.batata_finalize_stripe_order_refund(uuid, text, text, text, integer)
  to service_role;

notify pgrst, 'reload schema';
