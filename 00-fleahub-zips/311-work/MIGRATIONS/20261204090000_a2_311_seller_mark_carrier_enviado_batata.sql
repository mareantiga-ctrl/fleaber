-- A2-311 F-309-005 — seller mark carrier/DPD as enviado (separate from mão).
-- Chat was calling batata_seller_mark_hand_enviado after DPD label → not_hand_delivery.
-- DPD commercial OFF: wiring only. Requires label evidence; two-step accept→enviado
-- so OLD.dpd_accept_at satisfies ZIP208A C8-F-004 without commercial tracking sync.
-- Soft-hold / Stripe TEST / NO-GO unchanged. Does not widen hand RPC.

CREATE OR REPLACE FUNCTION public.batata_seller_mark_carrier_enviado(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_ord public.orders%rowtype;
  v_ship text;
  v_is_hand boolean;
  v_has_label boolean;
begin
  if p_order_id is null then
    return jsonb_build_object('ok', false, 'error', 'missing_order');
  end if;

  select * into v_ord from public.orders where id = p_order_id for update;
  if v_ord.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;

  if v_role is distinct from 'service_role' then
    if v_uid is null then
      return jsonb_build_object('ok', false, 'error', 'not_authenticated');
    end if;
    if v_uid is distinct from v_ord.seller_id then
      return jsonb_build_object('ok', false, 'error', 'seller_only');
    end if;
  end if;

  v_ship := lower(trim(coalesce(v_ord.shipping_method, '')));
  v_is_hand := public.batata_shipping_method_is_hand(v_ord.shipping_method)
    or v_ship in (
      'pickup', 'levantamento',
      'levantamento em mao', 'levantamento em mão'
    );
  if v_is_hand then
    return jsonb_build_object(
      'ok', false,
      'error', 'hand_use_hand_rpc',
      'shipping_method', v_ord.shipping_method
    );
  end if;

  -- Carrier / DPD methods only (explicit allow for dpd_* plus sealed non-hand).
  if not (
    v_ship like 'dpd_%'
    or v_ship in ('dpd_pickup', 'dpd_home', 'dpd_shop', 'carrier', 'envio', 'shipping')
    or (v_ship <> '' and not v_is_hand)
  ) then
    return jsonb_build_object(
      'ok', false,
      'error', 'not_carrier_delivery',
      'shipping_method', v_ord.shipping_method
    );
  end if;

  if lower(trim(coalesce(v_ord.status, ''))) = 'enviado' then
    return jsonb_build_object(
      'ok', true,
      'order_id', v_ord.id,
      'status', v_ord.status,
      'shipped_at', v_ord.shipped_at,
      'dpd_accept_at', v_ord.dpd_accept_at,
      'duplicate', true
    );
  end if;

  if lower(trim(coalesce(v_ord.status, ''))) not in (
    'pago', 'paid', 'aguarda_envio', 'em_preparacao', 'preparacao'
  ) then
    return jsonb_build_object(
      'ok', false,
      'error', 'invalid_status',
      'status', v_ord.status
    );
  end if;

  v_has_label :=
    nullif(trim(coalesce(v_ord.dpd_label_url, '')), '') is not null
    or nullif(trim(coalesce(v_ord.dpd_tracking_code, '')), '') is not null;
  if not v_has_label then
    return jsonb_build_object(
      'ok', false,
      'error', 'label_required',
      'order_id', v_ord.id
    );
  end if;

  begin
    perform set_config('batata.allow_order_status_transition', '1', true);
  exception when others then null;
  end;
  begin
    perform set_config('batata.allow_internal_order_cols', '1', true);
  exception when others then null;
  end;

  -- C8-F-004: enviado non-hand requires OLD.dpd_accept_at (not NEW in same UPDATE).
  if v_ord.dpd_accept_at is null then
    update public.orders
    set dpd_accept_at = timezone('utc', now()),
        dpd_phase = coalesce(nullif(trim(dpd_phase), ''), 'accept')
    where id = v_ord.id;
  end if;

  update public.orders
  set status = 'enviado',
      shipped_at = coalesce(shipped_at, timezone('utc', now()))
  where id = v_ord.id;

  select * into v_ord from public.orders where id = p_order_id;

  return jsonb_build_object(
    'ok', true,
    'order_id', v_ord.id,
    'status', v_ord.status,
    'shipped_at', v_ord.shipped_at,
    'dpd_accept_at', v_ord.dpd_accept_at
  );
end;
$function$;

REVOKE ALL ON FUNCTION public.batata_seller_mark_carrier_enviado(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.batata_seller_mark_carrier_enviado(uuid)
  TO authenticated, service_role;

COMMENT ON FUNCTION public.batata_seller_mark_carrier_enviado(uuid) IS
  'A2-311 F-309-005: seller marks carrier/DPD order enviado after label; two-step dpd_accept_at then status (C8-F-004). Hand must use batata_seller_mark_hand_enviado.';

NOTIFY pgrst, 'reload schema';
