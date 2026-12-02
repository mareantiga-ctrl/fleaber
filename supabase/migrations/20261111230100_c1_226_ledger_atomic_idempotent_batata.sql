-- SUPERSEDED BY ZIP228 — ver tool/reports/228-fecho/APPLY_ORDER.md
-- ZIP226 — insert de provas atomicamente idempotente (advisory lock + conflict).
-- PREPARADO; NÃO aplicar em PROD. Cadeia consolidada 226 (supersede 225/224 ledger).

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
  v_lock_key bigint;
begin
  -- Só service_role (Edge). Cron não escreve provas financeiras.
  if v_role is distinct from 'service_role' then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if v_obj is null or p_op_kind is null then
    raise exception 'invalid_args' using errcode = '22023';
  end if;

  if p_op_kind in ('refund', 'tip_settle', 'payout_finish') then
    if p_amount_cents is null or p_amount_cents <= 0 then
      raise exception 'amount_cents_required' using errcode = '22023';
    end if;
  end if;

  -- Lock transaccional por (kind, object) — serializa concorrência.
  v_lock_key := ('x' || substr(md5(p_op_kind || E'\n' || v_obj), 1, 16))::bit(64)::bigint;
  perform pg_advisory_xact_lock(v_lock_key);

  select * into v_existing
  from public.batata_stripe_verified_ops
  where op_kind = p_op_kind and stripe_object_id = v_obj
  for share;

  if found then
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

  begin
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
  exception when unique_violation then
    -- Corrida legítima: re-ler e validar exactidão.
    select * into v_existing
    from public.batata_stripe_verified_ops
    where op_kind = p_op_kind and stripe_object_id = v_obj;
    if not found then
      raise;
    end if;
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
  end;

  return v_id;
end;
$function$;

revoke all on function public.batata_stripe_record_verified_op(
  text, text, uuid, uuid, text, uuid, integer, text, jsonb, boolean
) from public, anon, authenticated;
grant execute on function public.batata_stripe_record_verified_op(
  text, text, uuid, uuid, text, uuid, integer, text, jsonb, boolean
) to service_role;

notify pgrst, 'reload schema';
