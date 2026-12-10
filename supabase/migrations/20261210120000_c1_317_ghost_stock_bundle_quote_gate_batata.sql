-- Mission 317 P0 — LM-01608 ghost stock + LM-01598/01607 quote-before-pay hard gate.
-- Stripe TEST / NO-GO. Do not apply to PROD until C1 ops authorize.
-- Structural: release holds on cancel (not presence probes); block pay_now before quoted_at.

-- =============================================================================
-- 1) LM-01608 — Release sibling unpaid holds when superseding / cancelling
-- =============================================================================

CREATE OR REPLACE FUNCTION public.batata_commerce_release_buyer_product_active_holds(
  p_buyer_id uuid,
  p_guest_session_id uuid,
  p_product_id uuid,
  p_keep_attempt_id uuid DEFAULT NULL
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_n int := 0;
BEGIN
  IF p_product_id IS NULL THEN
    RETURN 0;
  END IF;
  IF p_buyer_id IS NULL AND p_guest_session_id IS NULL THEN
    RETURN 0;
  END IF;

  UPDATE public.commerce_checkout_holds h
  SET status = 'released',
      released_at = timezone('utc', now())
  WHERE h.product_id = p_product_id
    AND h.status = 'active'
    AND h.released_at IS NULL
    AND (p_keep_attempt_id IS NULL OR h.attempt_id IS DISTINCT FROM p_keep_attempt_id)
    AND (
      (p_buyer_id IS NOT NULL AND h.buyer_id = p_buyer_id)
      OR (p_guest_session_id IS NOT NULL AND h.guest_session_id = p_guest_session_id)
    );

  GET DIAGNOSTICS v_n = ROW_COUNT;

  -- Cancel unpaid soft holds for the same buyer+SKU (not only reserva_pendente).
  -- Guards match batata_commerce_cancel_unpaid_order: no paid authority.
  UPDATE public.orders o
  SET status = 'cancelado',
      expiry_reason = coalesce(
        nullif(trim(o.expiry_reason), ''),
        'superseded_by_new_checkout'
      ),
      stripe_checkout_session_id = CASE
        WHEN coalesce(o.amount_paid_cents, 0) = 0 THEN NULL
        ELSE o.stripe_checkout_session_id
      END
  WHERE o.product_id = p_product_id
    AND lower(trim(coalesce(o.status, ''))) IN (
      'reserva_pendente', 'reservado', 'pendente', 'aguarda_confirmacao'
    )
    AND coalesce(o.amount_paid_cents, 0) = 0
    AND nullif(trim(coalesce(o.stripe_payment_intent_id, '')), '') IS NULL
    AND o.stripe_refund_id IS NULL
    AND (p_keep_attempt_id IS NULL OR o.checkout_attempt_id IS DISTINCT FROM p_keep_attempt_id)
    AND (
      (p_buyer_id IS NOT NULL AND o.buyer_id = p_buyer_id)
      OR (p_guest_session_id IS NOT NULL AND o.guest_session_id = p_guest_session_id)
    );

  RETURN v_n;
END;
$$;

REVOKE ALL ON FUNCTION public.batata_commerce_release_buyer_product_active_holds(uuid, uuid, uuid, uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.batata_commerce_release_buyer_product_active_holds(uuid, uuid, uuid, uuid)
  TO service_role;

-- Cancel unpaid: always release tech holds for the attempt (belt beyond trigger).
CREATE OR REPLACE FUNCTION public.batata_commerce_cancel_unpaid_order(
  p_order_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_row public.orders%ROWTYPE;
  v_st text;
  v_prior_cs text;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'auth_required');
  END IF;
  IF p_order_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'missing_order_id');
  END IF;

  SELECT * INTO v_row FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'order_not_found');
  END IF;

  IF v_row.buyer_id IS DISTINCT FROM v_uid
     AND v_row.seller_id IS DISTINCT FROM v_uid THEN
    RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
  END IF;

  v_st := lower(trim(coalesce(v_row.status, '')));
  IF v_st IN (
    'cancelado', 'cancelada', 'cancelled', 'canceled', 'cancelado_reembolsado'
  ) THEN
    -- Idempotent: still release any leftover active holds for this attempt.
    IF v_row.checkout_attempt_id IS NOT NULL THEN
      UPDATE public.commerce_checkout_holds h
      SET status = 'released',
          released_at = coalesce(h.released_at, timezone('utc', now()))
      WHERE h.attempt_id = v_row.checkout_attempt_id
        AND h.status = 'active'
        AND h.released_at IS NULL;
    END IF;
    RETURN jsonb_build_object(
      'ok', true,
      'already_cancelled', true,
      'prior_cs', nullif(trim(coalesce(v_row.stripe_checkout_session_id, '')), '')
    );
  END IF;

  IF v_st NOT IN (
    'reserva_pendente', 'reservado', 'pendente', 'aguarda_confirmacao'
  ) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_unpaid', 'status', v_st);
  END IF;

  IF coalesce(v_row.amount_paid_cents, 0) > 0
     OR nullif(trim(coalesce(v_row.stripe_payment_intent_id, '')), '') IS NOT NULL
     OR nullif(trim(coalesce(v_row.stripe_refund_id, '')), '') IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'has_payment_authority');
  END IF;

  v_prior_cs := nullif(trim(coalesce(v_row.stripe_checkout_session_id, '')), '');

  PERFORM set_config('batata.allow_internal_order_cols', '1', true);
  UPDATE public.orders
  SET status = 'cancelado',
      stripe_checkout_session_id = null,
      expiry_reason = coalesce(
        nullif(trim(expiry_reason), ''),
        'buyer_or_seller_cancel_unpaid'
      )
  WHERE id = p_order_id;

  IF v_row.checkout_attempt_id IS NOT NULL THEN
    UPDATE public.commerce_checkout_holds h
    SET status = 'released',
        released_at = timezone('utc', now())
    WHERE h.attempt_id = v_row.checkout_attempt_id
      AND h.status = 'active'
      AND h.released_at IS NULL;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'order_id', p_order_id,
    'prior_cs', v_prior_cs
  );
END;
$$;

REVOKE ALL ON FUNCTION public.batata_commerce_cancel_unpaid_order(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.batata_commerce_cancel_unpaid_order(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.batata_commerce_cancel_unpaid_order(uuid) TO service_role;

-- On terminal order status: release attempt holds + cancel sibling unpaid soft holds
-- for same buyer+product (ghost after cancelado_reembolsado / cancelado).
CREATE OR REPLACE FUNCTION public.trg_batata_release_holds_on_order_cancel()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  IF lower(trim(coalesce(NEW.status, ''))) IN (
       'cancelado', 'cancelled', 'expired', 'cancelado_reembolsado'
     )
     AND lower(trim(coalesce(OLD.status, ''))) IS DISTINCT FROM
         lower(trim(coalesce(NEW.status, ''))) THEN
    IF NEW.checkout_attempt_id IS NOT NULL THEN
      UPDATE public.commerce_checkout_holds h
      SET status = 'released',
          released_at = timezone('utc', now())
      WHERE h.attempt_id = NEW.checkout_attempt_id
        AND h.status = 'active'
        AND h.released_at IS NULL;
    END IF;

    -- Sibling unpaid checkout soft-holds only (not offer «reservado»).
    -- Full supersede (incl. reservado) stays in release_buyer_product on new begin.
    IF NEW.product_id IS NOT NULL
       AND (NEW.buyer_id IS NOT NULL OR NEW.guest_session_id IS NOT NULL) THEN
      UPDATE public.commerce_checkout_holds h
      SET status = 'released',
          released_at = timezone('utc', now())
      WHERE h.product_id = NEW.product_id
        AND h.status = 'active'
        AND h.released_at IS NULL
        AND (
          (NEW.buyer_id IS NOT NULL AND h.buyer_id = NEW.buyer_id)
          OR (NEW.guest_session_id IS NOT NULL AND h.guest_session_id = NEW.guest_session_id)
        )
        AND (
          NEW.checkout_attempt_id IS NULL
          OR h.attempt_id IS DISTINCT FROM NEW.checkout_attempt_id
        );

      UPDATE public.orders o
      SET status = 'cancelado',
          expiry_reason = coalesce(
            nullif(trim(o.expiry_reason), ''),
            'sibling_terminal_release'
          ),
          stripe_checkout_session_id = CASE
            WHEN coalesce(o.amount_paid_cents, 0) = 0 THEN NULL
            ELSE o.stripe_checkout_session_id
          END
      WHERE o.product_id = NEW.product_id
        AND o.id IS DISTINCT FROM NEW.id
        AND lower(trim(coalesce(o.status, ''))) IN ('reserva_pendente', 'pendente')
        AND coalesce(o.amount_paid_cents, 0) = 0
        AND nullif(trim(coalesce(o.stripe_payment_intent_id, '')), '') IS NULL
        AND o.stripe_refund_id IS NULL
        AND (
          (NEW.buyer_id IS NOT NULL AND o.buyer_id = NEW.buyer_id)
          OR (NEW.guest_session_id IS NOT NULL AND o.guest_session_id = NEW.guest_session_id)
        );
    END IF;

    -- Bundle purchased via pay_now without sealed quote: if all lines terminal,
    -- revert bundle so stock/UI is not stuck on a ghost «purchased» set.
    IF NEW.bundle_id IS NOT NULL THEN
      UPDATE public.product_bundles b
      SET status = 'cancelled',
          responded_at = coalesce(b.responded_at, timezone('utc', now()))
      WHERE b.id = NEW.bundle_id
        AND lower(trim(coalesce(b.status, ''))) = 'purchased'
        AND b.quoted_at IS NULL
        AND NOT EXISTS (
          SELECT 1
          FROM public.orders o
          WHERE o.bundle_id = b.id
            AND lower(trim(coalesce(o.status, ''))) NOT IN (
              'cancelado', 'cancelled', 'canceled', 'expired',
              'cancelado_reembolsado', 'rejected'
            )
        );
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_batata_release_holds_on_order_cancel ON public.orders;
CREATE TRIGGER trg_batata_release_holds_on_order_cancel
  AFTER UPDATE OF status ON public.orders
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_batata_release_holds_on_order_cancel();

-- held_qty: ignore reserva_pendente/pendente whose attempt is already abandoned
-- or whose linked hold is released (heal attempt–order lag).
CREATE OR REPLACE FUNCTION public.batata_product_held_qty(
  p_product_id uuid,
  p_exclude_order_id uuid DEFAULT NULL::uuid,
  p_exclude_order_ids uuid[] DEFAULT NULL::uuid[]
)
RETURNS integer
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  v_held int := 0;
  v_live int := 0;
  v_raffle int := 0;
  v_tech int := 0;
  v_pending_ttl interval := interval '90 minutes';
begin
  if p_product_id is null then
    return 0;
  end if;

  select coalesce(sum(greatest(coalesce(o.quantity, 1), 1)), 0)::int
    into v_held
  from public.orders o
  where o.product_id = p_product_id
    and (p_exclude_order_id is null or o.id is distinct from p_exclude_order_id)
    and (
      p_exclude_order_ids is null
      or cardinality(p_exclude_order_ids) = 0
      or not (o.id = any (p_exclude_order_ids))
    )
    and coalesce(o.status, '') not in (
      'cancelado', 'cancelled', 'rejected', 'expired', 'cancelado_reembolsado'
    )
    and (
      public.batata_order_status_holds_product_qty(o.status)
      or lower(trim(coalesce(o.status, ''))) = 'premio_rifa'
    )
    and (
      lower(trim(coalesce(o.status, ''))) in (
        'reservado', 'aguarda_confirmacao', 'aguarda_pagamento', 'premio_rifa'
      )
      or (
        lower(trim(coalesce(o.status, ''))) in ('reserva_pendente', 'pendente')
        and o.created_at > (timezone('utc', now()) - v_pending_ttl)
        and o.checkout_attempt_id is null
      )
    )
    -- Do not count soft holds tied to abandoned / timed-out attempts.
    and (
      o.checkout_attempt_id is null
      or not exists (
        select 1
        from public.commerce_checkout_attempts a
        where a.id = o.checkout_attempt_id
          and lower(trim(coalesce(a.status, ''))) in (
            'timed_out', 'payment_abandoned', 'cancelled', 'expired', 'failed'
          )
      )
    );

  select coalesce(sum(greatest(coalesce(r.requested_qty, 1), 1)), 0)::int
    into v_live
  from public.live_reservation_requests r
  join public.live_items li on li.id = r.live_item_id
  where r.status = 'accepted'
    and coalesce(li.product_id, li.checkout_product_id) = p_product_id
    and not exists (
      select 1 from public.orders o
      where o.buyer_id = r.buyer_id
        and (
          public.batata_order_status_is_sold_fulfilled(o.status)
          or coalesce(o.stock_units_applied, 0) > 0
        )
        and (
          o.live_item_id = r.live_item_id
          or exists (
            select 1 from public.commerce_checkout_holds h
            where h.reservation_request_id = r.id
              and h.attempt_id is not null
              and h.attempt_id = o.checkout_attempt_id
          )
        )
    );

  select coalesce(count(*)::int, 0)
    into v_raffle
  from public.live_raffle_winners w
  join public.live_raffles rf on rf.id = w.raffle_id
  join public.live_items li on li.id = rf.live_item_id
  where coalesce(li.product_id, li.checkout_product_id) = p_product_id
    and lower(trim(coalesce(rf.status, ''))) = 'drawn'
    and not exists (
      select 1 from public.orders o
      where o.live_raffle_id = rf.id
        and o.buyer_id = w.user_id
        and lower(trim(coalesce(o.status, ''))) in (
          'premio_rifa', 'pago', 'enviado', 'entregue', 'concluido',
          'aguarda_pagamento', 'aguarda_confirmacao', 'reservado'
        )
    );

  select coalesce(sum(h.quantity), 0)::int
    into v_tech
  from public.commerce_checkout_holds h
  where h.product_id = p_product_id
    and h.status = 'active'
    and h.released_at is null
    and h.covers_guaranteed = false
    and h.expires_at > timezone('utc', now())
    and not exists (
      select 1
      from public.orders o
      where o.checkout_attempt_id = h.attempt_id
        and (
          coalesce(o.stock_units_applied, 0) > 0
          or lower(trim(coalesce(o.status, ''))) in (
            'pago', 'enviado', 'entregue', 'concluido', 'cancelado_reembolsado',
            'cancelado', 'cancelled', 'expired'
          )
        )
    );

  return v_held + v_live + v_raffle + v_tech;
end;
$function$;

COMMENT ON FUNCTION public.batata_product_held_qty(uuid, uuid, uuid[]) IS
  'Mission 317 LM-01608: held qty ignores terminal/abandoned attempts; tech holds ignore cancelled siblings.';

-- One-shot heal: release active holds whose attempt orders are all terminal unpaid.
DO $$
BEGIN
  UPDATE public.commerce_checkout_holds h
  SET status = 'released',
      released_at = timezone('utc', now())
  WHERE h.status = 'active'
    AND h.released_at IS NULL
    AND EXISTS (
      SELECT 1
      FROM public.orders o
      WHERE o.checkout_attempt_id = h.attempt_id
        AND lower(trim(coalesce(o.status, ''))) IN (
          'cancelado', 'cancelled', 'expired', 'cancelado_reembolsado'
        )
    )
    AND NOT EXISTS (
      SELECT 1
      FROM public.orders o
      WHERE o.checkout_attempt_id = h.attempt_id
        AND lower(trim(coalesce(o.status, ''))) NOT IN (
          'cancelado', 'cancelled', 'expired', 'cancelado_reembolsado',
          'canceled', 'rejected'
        )
    );
END $$;

-- =============================================================================
-- 2) LM-01598 / LM-01607 — Hard gate: no pay_now before seller quote
-- =============================================================================

CREATE OR REPLACE FUNCTION public.batata_bundle_pay_now_begin(
  p_bundle_id uuid,
  p_shipping_method text,
  p_delivery jsonb DEFAULT '{}'::jsonb,
  p_client_idempotency_key text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_b public.product_bundles%rowtype;
  v_lines jsonb := '[]'::jsonb;
  v_pid uuid;
  v_qty int;
  v_begin jsonb;
  v_attempt_id uuid;
  v_ship text := nullif(trim(coalesce(p_shipping_method, '')), '');
  v_active_attempt uuid;
  v_quote_gate boolean := false;
  v_prize_addon boolean := false;
  v_ship_l text;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'auth_required');
  end if;
  if p_bundle_id is null then
    return jsonb_build_object('ok', false, 'error', 'missing_bundle');
  end if;
  if v_ship is null then
    return jsonb_build_object('ok', false, 'error', 'missing_shipping_method');
  end if;

  select * into v_b from public.product_bundles where id = p_bundle_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  if v_b.buyer_id is distinct from v_uid then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;

  if exists (
    select 1 from public.orders o
    where o.bundle_id = p_bundle_id
      and lower(coalesce(o.status, '')) in (
        'pago', 'paid', 'enviado', 'entregue', 'concluido', 'recebido', 'completed'
      )
  ) then
    return jsonb_build_object('ok', false, 'error', 'bundle_already_paid');
  end if;

  -- Prize-addon carve-out (juntar ao prémio): same-shipment pay without portes quote.
  v_ship_l := lower(v_ship);
  v_prize_addon :=
    exists (
      select 1 from public.orders o
      where o.bundle_id = p_bundle_id
        and lower(trim(coalesce(o.status, ''))) = 'premio_rifa'
    )
    or v_ship_l like '%prémio%'
    or v_ship_l like '%premio%'
    or v_ship_l like '%rifa%';

  v_quote_gate :=
    public.batata_flag_enabled('bundle_quote_before_pay_v1')
    and not v_prize_addon
    and (
      coalesce(v_b.rule_version, '') = 'quote_before_pay_v1'
      or v_b.seller_confirm_expires_at is not null
      or lower(trim(coalesce(v_b.status, ''))) in ('pending', 'awaiting_payment')
    );

  -- Mission 317: quote-before-pay rows MUST use batata_bundle_checkout_begin
  -- after seller confirm (quoted_at). Never open Stripe via pay_now.
  if v_quote_gate then
    return jsonb_build_object(
      'ok', false,
      'error', 'not_awaiting_payment',
      'status', v_b.status,
      'message', 'Aguarda a confirmação dos portes pelo vendedor antes de pagar.'
    );
  end if;

  select a.id into v_active_attempt
  from public.commerce_checkout_attempts a
  join public.orders o on o.checkout_attempt_id = a.id and o.bundle_id = p_bundle_id
  where lower(coalesce(a.status, '')) = 'payment_processing'
    and a.expires_at > timezone('utc', now())
    and a.buyer_id = v_uid
  order by a.created_at desc
  limit 1;
  if v_active_attempt is not null then
    return jsonb_build_object(
      'ok', true,
      'reused_attempt', true,
      'bundle_id', p_bundle_id,
      'checkout_attempt_id', v_active_attempt,
      'order_ids', (
        select coalesce(jsonb_agg(o.id), '[]'::jsonb)
        from public.orders o where o.checkout_attempt_id = v_active_attempt
      ),
      'items_cents', (select items_cents from public.commerce_checkout_attempts where id = v_active_attempt),
      'total_cents', (select total_cents from public.commerce_checkout_attempts where id = v_active_attempt),
      'shipping_cents', (select shipping_cents from public.commerce_checkout_attempts where id = v_active_attempt),
      'protection_fee_cents', (select protection_fee_cents from public.commerce_checkout_attempts where id = v_active_attempt)
    );
  end if;

  if lower(trim(coalesce(v_b.status, ''))) not in ('pending', 'purchased') then
    return jsonb_build_object(
      'ok', false,
      'error', 'invalid_bundle_status',
      'status', v_b.status
    );
  end if;
  if v_b.product_ids is null or cardinality(v_b.product_ids) < 1 then
    return jsonb_build_object('ok', false, 'error', 'empty_bundle');
  end if;

  for v_pid, v_qty in
    select x.pid, count(*)::int from unnest(v_b.product_ids) x(pid) group by x.pid
  loop
    v_lines := v_lines || jsonb_build_array(jsonb_build_object(
      'product_id', v_pid, 'quantity', v_qty
    ));
  end loop;

  perform set_config('batata.allow_internal_order_cols', '1', true);

  v_begin := public.batata_commerce_checkout_begin(
    v_lines,
    v_ship,
    'stripe',
    coalesce(p_delivery, '{}'::jsonb),
    null,
    coalesce(
      nullif(trim(coalesce(p_client_idempotency_key, '')), ''),
      'bundle_now:' || p_bundle_id::text
    ),
    false,
    null
  );
  if coalesce((v_begin->>'ok')::boolean, false) is not true then
    return v_begin;
  end if;

  v_attempt_id := nullif(v_begin->>'checkout_attempt_id', '')::uuid;

  if v_attempt_id is not null then
    update public.orders o
      set bundle_id = p_bundle_id
    where o.checkout_attempt_id = v_attempt_id
      and (o.bundle_id is distinct from p_bundle_id);

    update public.product_bundles set
      status = 'purchased',
      checkout_attempt_id = v_attempt_id
    where id = p_bundle_id;
  end if;

  return jsonb_build_object(
    'ok', true,
    'bundle_id', p_bundle_id,
    'checkout_attempt_id', v_attempt_id,
    'items_cents', v_begin->'items_cents',
    'shipping_cents', v_begin->'shipping_cents',
    'protection_fee_cents', v_begin->'protection_fee_cents',
    'total_cents', v_begin->'total_cents',
    'order_ids', v_begin->'order_ids',
    'begin', v_begin
  );
end;
$function$;

REVOKE ALL ON FUNCTION public.batata_bundle_pay_now_begin(uuid, text, jsonb, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.batata_bundle_pay_now_begin(uuid, text, jsonb, text)
  TO authenticated, service_role;

-- Quoted checkout: require sealed quote columns (quoted_at + grand_total_cents).
CREATE OR REPLACE FUNCTION public.batata_bundle_checkout_begin(
  p_bundle_id uuid,
  p_client_idempotency_key text default null,
  p_delivery jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_b public.product_bundles%rowtype;
  v_val jsonb;
  v_lines jsonb := '[]'::jsonb;
  v_pid uuid;
  v_qty int;
  v_delivery jsonb;
  v_begin jsonb;
  v_attempt_id uuid;
  v_total int;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'auth_required');
  end if;
  if not public.batata_flag_enabled('bundle_quote_before_pay_v1') then
    return jsonb_build_object('ok', false, 'error', 'flag_disabled');
  end if;

  perform public.batata_bundle_touch_expiry(p_bundle_id);
  select * into v_b from public.product_bundles where id = p_bundle_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  if v_b.buyer_id is distinct from v_uid then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;
  if v_b.status is distinct from 'awaiting_payment' then
    return jsonb_build_object('ok', false, 'error', 'not_awaiting_payment', 'status', v_b.status);
  end if;
  -- Mission 317 LM-01607: status alone is insufficient — require sealed quote.
  if v_b.quoted_at is null
     or v_b.grand_total_cents is null
     or coalesce(v_b.grand_total_cents, 0) < 50 then
    return jsonb_build_object(
      'ok', false,
      'error', 'not_awaiting_payment',
      'status', v_b.status,
      'message', 'Aguarda a confirmação dos portes pelo vendedor antes de pagar.'
    );
  end if;

  v_val := public.batata_bundle_validate_quote(p_bundle_id);
  if coalesce((v_val->>'ok')::boolean, false) is not true then
    perform public.batata_bundle_invalidate_stale_quote(p_bundle_id);
    return jsonb_build_object(
      'ok', false,
      'error', coalesce(v_val->>'error', 'quote_invalid'),
      'message', coalesce(v_val->>'message', 'Cotação inválida'),
      'validation', v_val
    );
  end if;

  for v_pid, v_qty in
    select x.pid, count(*)::int from unnest(v_b.product_ids) x(pid) group by x.pid
  loop
    v_lines := v_lines || jsonb_build_array(jsonb_build_object(
      'product_id', v_pid, 'quantity', v_qty
    ));
  end loop;

  v_delivery := coalesce(p_delivery, '{}'::jsonb) || jsonb_build_object(
    'shipping_modality', v_b.quote_shipping_modality,
    'shipping_weight_band', v_b.quote_weight_band,
    'shipping_weight_kg', v_b.quote_weight_kg,
    'use_delivery_weight', true,
    'seller_confirmed_weight', true,
    'shipping_cents_override', v_b.shipping_cents,
    'delivery_point_ref', coalesce(
      nullif(trim(coalesce(p_delivery->>'delivery_point_ref', '')), ''),
      v_b.quote_delivery_point_ref
    ),
    'point_ref', coalesce(
      nullif(trim(coalesce(p_delivery->>'point_ref', '')), ''),
      v_b.quote_delivery_point_ref
    )
  );

  v_begin := public.batata_commerce_checkout_begin(
    v_lines,
    coalesce(v_b.quote_shipping_method, 'Envio Transportadora (DPD)'),
    'stripe',
    v_delivery,
    null,
    coalesce(p_client_idempotency_key, 'bundle:' || p_bundle_id::text),
    true,
    null
  );
  if coalesce((v_begin->>'ok')::boolean, false) is not true then
    return v_begin;
  end if;

  v_attempt_id := nullif(v_begin->>'checkout_attempt_id', '')::uuid;
  v_total := coalesce((v_begin->>'total_cents')::int, 0);

  if v_attempt_id is not null
     and v_b.grand_total_cents is not null
     and v_total is distinct from v_b.grand_total_cents then
    update public.commerce_checkout_attempts set
      items_cents = v_b.articles_cents,
      shipping_cents = v_b.shipping_cents,
      protection_fee_cents = v_b.protection_cents,
      total_cents = v_b.grand_total_cents
    where id = v_attempt_id;
    perform public.batata_commerce_seal_attempt_orders_shipping(v_attempt_id);
    v_total := v_b.grand_total_cents;
  end if;

  if v_attempt_id is not null then
    update public.orders o
      set bundle_id = p_bundle_id
    where o.checkout_attempt_id = v_attempt_id
      and (o.bundle_id is distinct from p_bundle_id);

    update public.product_bundles set
      checkout_attempt_id = v_attempt_id
    where id = p_bundle_id;
  end if;

  return jsonb_build_object(
    'ok', true,
    'bundle_id', p_bundle_id,
    'checkout_attempt_id', v_attempt_id,
    'articles_cents', v_b.articles_cents,
    'shipping_cents', v_b.shipping_cents,
    'protection_cents', v_b.protection_cents,
    'total_cents', coalesce(v_b.grand_total_cents, v_total),
    'order_ids', v_begin->'order_ids',
    'begin', v_begin
  );
end;
$$;

revoke all on function public.batata_bundle_checkout_begin(uuid, text, jsonb) from public;
grant execute on function public.batata_bundle_checkout_begin(uuid, text, jsonb)
  to authenticated, service_role;

COMMENT ON FUNCTION public.batata_bundle_pay_now_begin(uuid, text, jsonb, text) IS
  'Mission 317: blocks quote_before_pay bundles (not_awaiting_payment) except prize-addon.';

COMMENT ON FUNCTION public.batata_bundle_checkout_begin(uuid, text, jsonb) IS
  'Mission 317: requires awaiting_payment + quoted_at + grand_total_cents before Stripe.';
