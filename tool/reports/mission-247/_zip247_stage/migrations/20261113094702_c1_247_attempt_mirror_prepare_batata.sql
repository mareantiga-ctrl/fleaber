-- C1 ZIP 247 / A1-N02 — prepare idempotent attempt↔order Stripe mirror RPC.
-- Does NOT auto-heal. Operator calls with service_role after Stripe RO confirm.
-- STOP: no PROD invoke without GO.

create or replace function public.batata_commerce_mirror_attempt_from_order(
  p_attempt_id uuid,
  p_dry_run boolean default true
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text := coalesce(auth.role(), '');
  a public.commerce_checkout_attempts%rowtype;
  o public.orders%rowtype;
  v_new_status text;
begin
  if v_role is distinct from 'service_role'
     and current_user is distinct from 'postgres' then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  select * into a from public.commerce_checkout_attempts where id = p_attempt_id for update;
  if a.id is null then
    return jsonb_build_object('ok', false, 'error', 'attempt_not_found');
  end if;

  select * into o from public.orders where checkout_attempt_id = a.id order by created_at desc limit 1;
  if o.id is null then
    return jsonb_build_object('ok', false, 'error', 'order_not_found');
  end if;

  if nullif(trim(coalesce(o.stripe_payment_intent_id, '')), '') is null
     and nullif(trim(coalesce(o.stripe_checkout_session_id, '')), '') is null then
    return jsonb_build_object('ok', false, 'error', 'order_has_no_stripe_ids');
  end if;

  if nullif(trim(coalesce(o.stripe_refund_id, '')), '') is not null then
    v_new_status := 'refunded_terminal';
  elsif lower(trim(coalesce(o.status, ''))) in (
    'pago', 'enviado', 'entregue', 'concluido', 'cancelado_reembolsado'
  ) then
    v_new_status := case
      when lower(trim(o.status)) = 'cancelado_reembolsado' then 'refunded_terminal'
      else 'paid'
    end;
  else
    v_new_status := a.status;
  end if;

  if p_dry_run then
    return jsonb_build_object(
      'ok', true,
      'dry_run', true,
      'attempt_id', a.id,
      'order_id', o.id,
      'from_status', a.status,
      'to_status', v_new_status,
      'pi', o.stripe_payment_intent_id,
      'cs', o.stripe_checkout_session_id,
      'refund', o.stripe_refund_id
    );
  end if;

  update public.commerce_checkout_attempts
  set
    stripe_payment_intent_id = coalesce(
      nullif(trim(stripe_payment_intent_id), ''),
      o.stripe_payment_intent_id
    ),
    stripe_checkout_session_id = coalesce(
      nullif(trim(stripe_checkout_session_id), ''),
      o.stripe_checkout_session_id
    ),
    status = v_new_status,
    updated_at = timezone('utc', now())
  where id = a.id;

  return jsonb_build_object(
    'ok', true,
    'dry_run', false,
    'attempt_id', a.id,
    'order_id', o.id,
    'status', v_new_status
  );
end;
$$;

revoke all on function public.batata_commerce_mirror_attempt_from_order(uuid, boolean)
  from public, anon, authenticated;
grant execute on function public.batata_commerce_mirror_attempt_from_order(uuid, boolean)
  to service_role;

comment on function public.batata_commerce_mirror_attempt_from_order(uuid, boolean) is
  'ZIP247/N02: mirror order Stripe IDs onto timed_out attempt. dry_run=true by default.';

notify pgrst, 'reload schema';
