-- SUPERSEDED BY ZIP224 — NÃO aplicar; ver tool/reports/224-fecho/APPLY_ORDER.md
-- ZIP223 / P0 financeiro — PREPARADO; NÃO aplicar em PROD sem autorização.
-- Supersede parcial do 222: service_role NÃO basta — exige prova em
-- batata_stripe_verified_ops gravada pela Edge APÓS confirmação Stripe API/webhook.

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
  source text not null default 'edge_stripe_api'
    check (source in ('edge_stripe_api', 'stripe_webhook', 'edge_reconcile')),
  payload jsonb not null default '{}'::jsonb,
  verified_at timestamptz not null default timezone('utc', now()),
  constraint batata_stripe_verified_ops_object_chk
    check (length(trim(stripe_object_id)) >= 3)
);

create unique index if not exists uq_batata_stripe_verified_ops_kind_object
  on public.batata_stripe_verified_ops (op_kind, stripe_object_id);

create index if not exists idx_batata_stripe_verified_ops_order
  on public.batata_stripe_verified_ops (order_id)
  where order_id is not null;

create index if not exists idx_batata_stripe_verified_ops_tip
  on public.batata_stripe_verified_ops (tip_id)
  where tip_id is not null;

alter table public.batata_stripe_verified_ops enable row level security;

revoke all on table public.batata_stripe_verified_ops from public, anon, authenticated;
grant select, insert on table public.batata_stripe_verified_ops to service_role;

drop policy if exists batata_stripe_verified_ops_service_all on public.batata_stripe_verified_ops;
create policy batata_stripe_verified_ops_service_all
  on public.batata_stripe_verified_ops
  for all to service_role
  using (true)
  with check (true);

-- Registo atómico (só service_role). Idempotente por (kind, object_id).
create or replace function public.batata_stripe_record_verified_op(
  p_op_kind text,
  p_stripe_object_id text,
  p_order_id uuid default null,
  p_tip_id uuid default null,
  p_payout_idempotency_key text default null,
  p_attempt_id uuid default null,
  p_amount_cents integer default null,
  p_source text default 'edge_stripe_api',
  p_payload jsonb default '{}'::jsonb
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
begin
  if v_role is distinct from 'service_role' then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if v_obj is null or p_op_kind is null then
    raise exception 'invalid_args' using errcode = '22023';
  end if;

  insert into public.batata_stripe_verified_ops (
    op_kind, stripe_object_id, order_id, tip_id, payout_idempotency_key,
    attempt_id, amount_cents, source, payload
  ) values (
    p_op_kind, v_obj, p_order_id, p_tip_id, nullif(trim(coalesce(p_payout_idempotency_key, '')), ''),
    p_attempt_id, p_amount_cents, coalesce(nullif(trim(p_source), ''), 'edge_stripe_api'),
    coalesce(p_payload, '{}'::jsonb)
  )
  on conflict (op_kind, stripe_object_id) do update
    set amount_cents = coalesce(excluded.amount_cents, batata_stripe_verified_ops.amount_cents),
        order_id = coalesce(excluded.order_id, batata_stripe_verified_ops.order_id),
        tip_id = coalesce(excluded.tip_id, batata_stripe_verified_ops.tip_id),
        payout_idempotency_key = coalesce(
          excluded.payout_idempotency_key,
          batata_stripe_verified_ops.payout_idempotency_key
        ),
        attempt_id = coalesce(excluded.attempt_id, batata_stripe_verified_ops.attempt_id),
        payload = batata_stripe_verified_ops.payload || excluded.payload,
        verified_at = timezone('utc', now())
  returning id into v_id;

  return v_id;
end;
$function$;

revoke all on function public.batata_stripe_record_verified_op(
  text, text, uuid, uuid, text, uuid, integer, text, jsonb
) from public, anon, authenticated;
grant execute on function public.batata_stripe_record_verified_op(
  text, text, uuid, uuid, text, uuid, integer, text, jsonb
) to service_role;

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
begin
  if v_obj is null or p_op_kind is null then
    return false;
  end if;
  return exists (
    select 1
    from public.batata_stripe_verified_ops v
    where v.op_kind = p_op_kind
      and v.stripe_object_id = v_obj
      and (p_order_id is null or v.order_id is not distinct from p_order_id)
      and (p_tip_id is null or v.tip_id is not distinct from p_tip_id)
      and (p_attempt_id is null or v.attempt_id is not distinct from p_attempt_id)
      and (
        p_amount_cents is null
        or v.amount_cents is null
        or v.amount_cents = p_amount_cents
      )
      and (
        p_payout_key is null
        or v.payout_idempotency_key is not distinct from nullif(trim(p_payout_key), '')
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

-- ========== refund: exige prova Stripe ==========
revoke all on function public.batata_finalize_stripe_order_refund(uuid, text, text, text, integer)
  from public, anon, authenticated;
grant execute on function public.batata_finalize_stripe_order_refund(uuid, text, text, text, integer)
  to service_role;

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
  v_already boolean := false;
  v_terminal text;
  v_refund text := nullif(trim(coalesce(p_refund_id, '')), '');
begin
  if v_role is distinct from 'service_role'
     and coalesce(current_setting('batata.wallet_internal', true), '') <> '1'
  then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if p_order_id is null or v_refund is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_args');
  end if;

  -- ZIP223: formato + prova independente (Edge gravou após Stripe.refunds.create/retrieve).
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

  -- PI da encomenda deve bater com o parâmetro quando ambos existem.
  if nullif(trim(coalesce(p_payment_intent_id, '')), '') is not null
     and nullif(trim(coalesce(v_order.stripe_payment_intent_id, '')), '') is not null
     and trim(p_payment_intent_id) is distinct from trim(v_order.stripe_payment_intent_id)
  then
    return jsonb_build_object('ok', false, 'error', 'payment_intent_mismatch');
  end if;

  v_status := lower(trim(coalesce(v_order.status, '')));
  v_terminal := case when v_status = 'devolvida' then 'devolvida' else 'cancelado' end;

  if nullif(trim(coalesce(v_order.stripe_refund_id, '')), '') is not null then
    v_already := true;
    if v_order.stripe_refund_id is distinct from v_refund then
      return jsonb_build_object(
        'ok', false,
        'error', 'refund_id_mismatch',
        'existing', v_order.stripe_refund_id
      );
    end if;
    if v_status is distinct from v_terminal
       and v_status is distinct from 'cancelado'
       and v_status is distinct from 'cancelled'
       and v_status is distinct from 'devolvida' then
      update public.orders set status = v_terminal where id = p_order_id;
    end if;
    return jsonb_build_object(
      'ok', true,
      'idempotent', true,
      'already_refunded', true,
      'refund_id', v_order.stripe_refund_id,
      'status', coalesce(
        (select lower(trim(status)) from public.orders where id = p_order_id),
        v_terminal
      )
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
    amount_paid_cents = coalesce(
      amount_paid_cents,
      case when p_amount_cents is not null and p_amount_cents > 0 then p_amount_cents else null end
    ),
    status = v_terminal
  where id = p_order_id;

  return jsonb_build_object(
    'ok', true,
    'idempotent', false,
    'already_refunded', false,
    'refund_id', v_refund,
    'status', v_terminal
  );
end;
$function$;

revoke all on function public.batata_finalize_stripe_order_refund(uuid, text, text, text, integer)
  from public, anon, authenticated;
grant execute on function public.batata_finalize_stripe_order_refund(uuid, text, text, text, integer)
  to service_role;

notify pgrst, 'reload schema';
