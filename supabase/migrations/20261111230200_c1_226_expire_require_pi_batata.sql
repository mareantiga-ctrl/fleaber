-- SUPERSEDED BY ZIP228 — ver tool/reports/228-fecho/APPLY_ORDER.md
-- ZIP226 — antes de expirar com refs Stripe, exigir PI confirmado quando aplicável.
-- PREPARADO; NÃO aplicar em PROD. Cadeia consolidada 226 (supersede 225 expire).

create or replace function public.batata_expire_commerce_attempt_after_stripe(
  p_attempt_id uuid,
  p_stripe_status text default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_role text := coalesce(auth.role(), '');
  v_att public.commerce_checkout_attempts%rowtype;
  v_h int := 0;
  v_o int := 0;
  v_st text := lower(trim(coalesce(p_stripe_status, '')));
  v_has_pi boolean;
  v_proof_pi text;
begin
  if v_role is distinct from 'service_role' then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if p_attempt_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_args');
  end if;

  select * into v_att
  from public.commerce_checkout_attempts
  where id = p_attempt_id
  for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;

  v_has_pi := nullif(trim(coalesce(v_att.stripe_payment_intent_id, '')), '') is not null
    or nullif(trim(coalesce(v_att.stripe_checkout_session_id, '')), '') is not null;

  if v_st in ('paid', 'complete', 'payment_succeeded', 'succeeded') then
    if not public.batata_stripe_has_verified_op(
      'checkout_paid_skip_expire', p_attempt_id::text, null, null, null, null, p_attempt_id
    ) then
      return jsonb_build_object('ok', false, 'error', 'stripe_paid_skip_not_verified');
    end if;
    update public.commerce_checkout_expire_queue
    set processed_at = timezone('utc', now()),
        stripe_status = v_st,
        last_error = null,
        locked_at = null,
        lock_token = null,
        result = jsonb_build_object('ok', true, 'skipped', true, 'reason', 'paid')
    where attempt_id = p_attempt_id;
    return jsonb_build_object('ok', true, 'skipped', true, 'reason', 'paid');
  end if;

  if not public.batata_stripe_expire_status_is_terminal_safe(v_st) then
    return jsonb_build_object(
      'ok', false, 'error', 'stripe_status_not_terminal_safe', 'status', v_st
    );
  end if;

  if not public.batata_stripe_has_verified_op(
    'checkout_expire_ok', p_attempt_id::text, null, null, null, null, p_attempt_id
  ) then
    return jsonb_build_object('ok', false, 'error', 'stripe_expire_not_verified');
  end if;

  -- Prova com stripe_status exacto.
  if not exists (
    select 1 from public.batata_stripe_verified_ops v
    where v.op_kind = 'checkout_expire_ok'
      and v.stripe_object_id = p_attempt_id::text
      and v.attempt_id = p_attempt_id
      and lower(trim(coalesce(v.payload->>'stripe_status', ''))) = v_st
  ) then
    return jsonb_build_object('ok', false, 'error', 'expire_proof_status_mismatch');
  end if;

  select lower(trim(coalesce(v.payload->>'pi_status', '')))
    into v_proof_pi
  from public.batata_stripe_verified_ops v
  where v.op_kind = 'checkout_expire_ok'
    and v.stripe_object_id = p_attempt_id::text
    and v.attempt_id = p_attempt_id
    and lower(trim(coalesce(v.payload->>'stripe_status', ''))) = v_st
  limit 1;

  if v_has_pi and v_st is distinct from 'no_stripe_objects' then
    -- ZIP225: Edge deve ter inspeccionado o PI (ou confirmado ausência).
    if not exists (
      select 1 from public.batata_stripe_verified_ops v
      where v.op_kind = 'checkout_expire_ok'
        and v.stripe_object_id = p_attempt_id::text
        and coalesce((v.payload->>'pi_inspected')::boolean, false) is true
    ) then
      return jsonb_build_object('ok', false, 'error', 'payment_intent_not_confirmed');
    end if;

    if coalesce(v_proof_pi, '') in (
      'processing', 'requires_action', 'requires_confirmation',
      'requires_payment_method', 'requires_capture', 'succeeded'
    ) then
      return jsonb_build_object(
        'ok', false,
        'error', 'payment_intent_not_terminal_for_expire',
        'pi_status', v_proof_pi
      );
    end if;
  end if;

  if v_att.status = 'payment_succeeded' then
    return jsonb_build_object('ok', true, 'skipped', true, 'reason', 'already_succeeded');
  end if;

  update public.commerce_checkout_holds
  set status = 'released', released_at = timezone('utc', now())
  where attempt_id = p_attempt_id and status = 'active';
  get diagnostics v_h = row_count;

  update public.commerce_checkout_attempts
  set status = 'timed_out', updated_at = timezone('utc', now())
  where id = p_attempt_id
    and status is distinct from 'payment_succeeded';

  update public.orders o
  set status = 'cancelado', expiry_reason = 'payment_processing'
  where o.checkout_attempt_id = p_attempt_id
    and lower(trim(coalesce(o.status, ''))) in (
      'reserva_pendente', 'pendente', 'aguarda_pagamento',
      'aguarda_confirmacao', 'reservado'
    );
  get diagnostics v_o = row_count;

  update public.commerce_checkout_expire_queue
  set processed_at = timezone('utc', now()),
      stripe_status = v_st,
      last_error = null,
      locked_at = null,
      lock_token = null,
      result = jsonb_build_object('ok', true, 'holds_released', v_h, 'orders_cancelled', v_o)
  where attempt_id = p_attempt_id;

  return jsonb_build_object(
    'ok', true, 'holds_released', v_h, 'orders_cancelled', v_o, 'status', 'timed_out'
  );
end;
$function$;

revoke all on function public.batata_expire_commerce_attempt_after_stripe(uuid, text)
  from public, anon, authenticated;
grant execute on function public.batata_expire_commerce_attempt_after_stripe(uuid, text)
  to service_role;

notify pgrst, 'reload schema';
