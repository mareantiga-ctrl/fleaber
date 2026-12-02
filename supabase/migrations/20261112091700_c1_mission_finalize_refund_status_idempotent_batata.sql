-- C1 mission · finalize refund: idempotent path must still move status off pago.
-- Root cause (Stripe e2e R4): refund-order persists stripe_refund_id early;
-- batata_finalize_stripe_order_refund then early-returns idempotent with
-- status=cancelado in JSON only — order row stayed pago.
-- Reversible: restore prior function body.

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

  perform set_config('batata.allow_internal_order_cols', '1', true);

  if nullif(trim(coalesce(v_order.stripe_refund_id, '')), '') is not null then
    if v_order.stripe_refund_id is distinct from v_refund then
      return jsonb_build_object('ok', false, 'error', 'refund_id_mismatch');
    end if;
    -- Idempotent: still heal status if early Edge write left row on pago/etc.
    if v_status is distinct from v_terminal
       and v_status not in ('devolvida', 'cancelado', 'cancelada', 'reembolsado') then
      update public.orders
      set
        status = v_terminal,
        stripe_refunded_at = coalesce(stripe_refunded_at, now()),
        stripe_payment_intent_id = coalesce(
          nullif(trim(coalesce(p_payment_intent_id, '')), ''),
          stripe_payment_intent_id
        ),
        stripe_checkout_session_id = coalesce(
          nullif(trim(coalesce(p_session_id, '')), ''),
          stripe_checkout_session_id
        ),
        amount_paid_cents = coalesce(amount_paid_cents, p_amount_cents)
      where id = p_order_id;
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
