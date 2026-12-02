-- A2-310.2 / OM-A2-3102-LEDGER6 + F-A4-301-003/004 + OM-A2-3102-ORPHAN-20570
-- BATATA: minimal; no fake money; keep QA holds; no soft-hold 300.
--
-- 1) Stock visitor opacity: hub_published gate must NOT hide items during
--    an active broadcast (live commerce). Hub shop remains hub-gated.
-- 2) Orphan Stripe PI registry (evidence only — insert-only ops table).
-- 3) Helper notes for webhook liquidated terminals (cancelado*).

-- ---------------------------------------------------------------------------
-- F-A4-301-003 / 004 — stock during broadcasting even if hub_published=false
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.batata_live_item_stock(p_live_item_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_li public.live_items%rowtype;
  v_live public.lives%rowtype;
  v_total integer;
  v_blocked integer := 0;
  v_blocked_orders integer := 0;
  v_blocked_cross_res integer := 0;
  v_reserved_accepted integer := 0;
  v_pending_bag integer := 0;
  v_sold_converted integer := 0;
  v_sold_orders integer := 0;
  v_available integer;
  v_product_id uuid;
  v_seller uuid;
  v_unit_price numeric;
  v_live_only boolean := false;
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_staff boolean := false;
  v_engine boolean := false;
  v_lineage uuid;
  v_hub boolean := false;
  v_buyer_bag boolean := false;
  v_broadcasting boolean := false;
begin
  -- C1-308: engine/service bypass visitor opacity.
  v_engine :=
    v_role in ('service_role', 'supabase_admin')
    or coalesce(current_setting('batata.allow_internal_order_cols', true), '') = '1'
    or coalesce(current_setting('batata.commerce_engine', true), '') = '1'
    or coalesce(current_setting('batata.commerce_confirm', true), '') = '1'
    or (
      coalesce(nullif(current_setting('request.jwt.claims', true), ''), '') = ''
      and session_user in ('postgres', 'supabase_admin')
    );
  if v_engine then
    v_staff := true;
  end if;

  select * into v_li from public.live_items where id = p_live_item_id;
  if v_li.id is null then
    return jsonb_build_object('ok', false, 'error', 'live_item_not_found');
  end if;

  select * into v_live from public.lives where id = v_li.live_id;
  v_seller := coalesce(v_live.seller_id, v_live.vendedor_id);
  v_lineage := coalesce(v_li.logical_item_id, v_li.id);
  v_broadcasting := public.batata_live_is_broadcasting(v_li.live_id);

  if v_uid is not null and v_seller is not null then
    v_staff := coalesce(v_staff, false)
      or public.batata_staff_has_permission(v_seller, 'can_manage_chat')
      or v_uid = v_seller;
  end if;

  if v_uid is not null then
    select exists (
      select 1
      from public.live_reservation_requests r
      where r.live_item_id = v_li.id
        and r.buyer_id = v_uid
        and r.status in ('pending', 'accepted')
    ) into v_buyer_bag;
  end if;

  select coalesce(p.hub_published, false) into v_hub
  from public.profiles p where p.id = v_seller;

  if not coalesce(v_staff, false) then
    -- A2-310.2: during broadcast, live catalog is visible even without Hub.
    -- Outside broadcast: hub_published OR buyer bag (pay window after ended).
    if not coalesce(v_hub, false)
       and not coalesce(v_broadcasting, false)
       and not coalesce(v_buyer_bag, false) then
      return jsonb_build_object('ok', false, 'error', 'live_item_not_found');
    end if;
    if not coalesce(v_buyer_bag, false) then
      if not coalesce(v_broadcasting, false)
         or lower(trim(coalesce(v_li.status, ''))) in (
           'paused', 'inactive', 'sold', 'reserved_full'
         ) then
        return jsonb_build_object('ok', false, 'error', 'live_item_not_found');
      end if;
      if lower(trim(coalesce(v_li.item_kind, ''))) = 'live_only'
         and coalesce(v_li.quantity, 0) <= 0 then
        return jsonb_build_object('ok', false, 'error', 'live_item_not_found');
      end if;
    end if;
  end if;

  v_live_only := lower(trim(coalesce(v_li.item_kind, ''))) = 'live_only';
  v_total := public.batata_live_item_total_qty(v_li.id);
  v_product_id := coalesce(v_li.product_id, v_li.checkout_product_id);

  if v_product_id is not null then
    select coalesce(sum(o.quantity), 0)::int into v_blocked_orders
    from public.orders o
    where o.product_id = v_product_id
      and coalesce(o.status, '') not in ('cancelado', 'cancelled', 'rejected', 'expired')
      and lower(trim(coalesce(o.status, ''))) in (
        'reservado', 'aguarda_confirmacao', 'pendente',
        'pedido_devolucao', 'em_devolucao'
      );

    select coalesce(sum(r.requested_qty), 0)::int into v_blocked_cross_res
    from public.live_reservation_requests r
    join public.live_items li2 on li2.id = r.live_item_id
    where public.batata_lrr_counts_in_cross_block(r.status, r.request_kind)
      and li2.id <> v_li.id
      and coalesce(li2.product_id, li2.checkout_product_id) = v_product_id;

    if v_live_only and v_lineage is not null then
      select coalesce(sum(r.requested_qty), 0)::int
      into v_blocked_cross_res
      from public.live_reservation_requests r
      join public.live_items li2 on li2.id = r.live_item_id
      where public.batata_lrr_counts_in_cross_block(r.status, r.request_kind)
        and li2.id <> v_li.id
        and (
          coalesce(li2.product_id, li2.checkout_product_id) = v_product_id
          or coalesce(li2.logical_item_id, li2.id) = v_lineage
        );
    end if;
  elsif v_live_only and v_lineage is not null then
    select coalesce(sum(r.requested_qty), 0)::int into v_blocked_cross_res
    from public.live_reservation_requests r
    join public.live_items li2 on li2.id = r.live_item_id
    where public.batata_lrr_counts_in_cross_block(r.status, r.request_kind)
      and li2.id <> v_li.id
      and coalesce(li2.logical_item_id, li2.id) = v_lineage;
  elsif v_seller is not null
    and v_li.ref_code is not null
    and trim(v_li.ref_code) <> '' then
    select coalesce(sum(r.requested_qty), 0)::int into v_blocked_cross_res
    from public.live_reservation_requests r
    join public.live_items li2 on li2.id = r.live_item_id
    join public.lives l2 on l2.id = li2.live_id
    where public.batata_lrr_counts_in_cross_block(r.status, r.request_kind)
      and li2.id <> v_li.id
      and lower(trim(li2.ref_code)) = lower(trim(v_li.ref_code))
      and coalesce(l2.seller_id, l2.vendedor_id) = v_seller;
  end if;

  v_blocked := v_blocked_orders + v_blocked_cross_res;

  select coalesce(sum(r.requested_qty), 0)::int into v_reserved_accepted
  from public.live_reservation_requests r
  where r.live_item_id = v_li.id
    and r.status = 'accepted'
    and not exists (
      select 1 from public.orders o
      where o.buyer_id = r.buyer_id
        and (
          public.batata_order_status_is_sold_fulfilled(o.status)
          or coalesce(o.stock_units_applied, 0) > 0
        )
        and (
          o.live_item_id = v_li.id
          or (
            o.live_id = v_li.live_id
            and v_product_id is not null
            and o.product_id = v_product_id
          )
        )
    );

  select coalesce(sum(r.requested_qty), 0)::int into v_pending_bag
  from public.live_reservation_requests r
  where r.live_item_id = v_li.id
    and r.status = 'pending'
    and r.source in ('fleaber_live', 'facebook_manual', 'helper_manual')
    and not exists (
      select 1 from public.orders o
      where o.buyer_id = r.buyer_id
        and o.live_item_id = v_li.id
        and (
          public.batata_order_status_is_sold_fulfilled(o.status)
          or coalesce(o.stock_units_applied, 0) > 0
        )
    );

  select coalesce(sum(r.requested_qty), 0)::int into v_sold_converted
  from public.live_reservation_requests r
  where r.live_item_id = v_li.id and r.status = 'converted';

  select coalesce(sum(o.quantity), 0)::int into v_sold_orders
  from public.orders o
  where (
      public.batata_order_status_is_sold_fulfilled(o.status)
      or coalesce(o.stock_units_applied, 0) > 0
    )
    and (
      o.live_item_id = v_li.id
      or (
        o.live_id = v_li.live_id
        and v_product_id is not null
        and o.product_id = v_product_id
      )
    );

  v_sold_converted := greatest(v_sold_converted, v_sold_orders);
  v_available := v_total - v_blocked - v_reserved_accepted;
  if v_live_only or v_product_id is null then
    v_available := v_available - v_sold_converted;
  elsif v_sold_converted >= greatest(v_total, 1) then
    v_available := 0;
  end if;
  if v_available < 0 then v_available := 0; end if;

  if v_li.product_id is not null then
    select coalesce(nullif(v_li.price, 0), p.price) into v_unit_price
    from public.products p where p.id = v_li.product_id;
  else
    v_unit_price := v_li.price;
  end if;

  return jsonb_build_object(
    'ok', true,
    'live_item_id', v_li.id,
    'live_id', v_li.live_id,
    'item_kind', v_li.item_kind,
    'product_id', v_li.product_id,
    'checkout_product_id', v_li.checkout_product_id,
    'ref_code', v_li.ref_code,
    'total_qty', v_total,
    'blocked_qty', v_blocked,
    'reserved_accepted_qty', v_reserved_accepted,
    'pending_bag_qty', v_pending_bag,
    'sold_converted_qty', v_sold_converted,
    'available_qty', v_available,
    'live_status', v_live.status,
    'price', v_unit_price
  );
end;
$function$;

COMMENT ON FUNCTION public.batata_live_item_stock(uuid) IS
  'A2-310.2: engine bypass + broadcast visibility without hub_published; pending not in blocked.';

-- ---------------------------------------------------------------------------
-- OM-A2-3102-ORPHAN-20570 — evidence registry (no wallet invent)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.stripe_orphan_payment_intents (
  stripe_payment_intent_id text PRIMARY KEY,
  amount_received_cents integer NOT NULL DEFAULT 0,
  amount_refunded_cents integer NOT NULL DEFAULT 0,
  currency text NOT NULL DEFAULT 'eur',
  livemode boolean NOT NULL DEFAULT false,
  meta_order_id text,
  meta_order_exists_in_bd boolean,
  status text NOT NULL DEFAULT 'documented',
  notes text,
  first_seen_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  mission_tag text,
  CONSTRAINT stripe_orphan_pi_status_chk CHECK (
    status IN (
      'documented',
      'awaiting_owner_refund_auth',
      'refunded_test',
      'kept_open'
    )
  )
);

COMMENT ON TABLE public.stripe_orphan_payment_intents IS
  'A2-310.2 evidence of Stripe PIs with no BD order. No wallet/ledger invent. TEST refunds only with owner auth.';

ALTER TABLE public.stripe_orphan_payment_intents ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.stripe_orphan_payment_intents FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON TABLE public.stripe_orphan_payment_intents TO service_role;
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'fleaber_c3_ro') THEN
    GRANT SELECT ON TABLE public.stripe_orphan_payment_intents TO fleaber_c3_ro;
  END IF;
END $$;

DROP POLICY IF EXISTS stripe_orphan_pi_service_all ON public.stripe_orphan_payment_intents;
CREATE POLICY stripe_orphan_pi_service_all
  ON public.stripe_orphan_payment_intents
  FOR ALL
  TO service_role
  USING (true)
  WITH CHECK (true);

-- ---------------------------------------------------------------------------
-- Hand mark: never treat dpd_pickup as hand (RT-HAND / F-A2-299 residual)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.batata_seller_mark_hand_enviado(p_order_id uuid)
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
  -- A2-310.2: explicit reject of carrier pickups before loose 'pickup' tokens.
  if v_ship like 'dpd_%' or v_ship in ('dpd_pickup', 'dpd_home', 'dpd_shop') then
    return jsonb_build_object(
      'ok', false,
      'error', 'not_hand_delivery',
      'shipping_method', v_ord.shipping_method
    );
  end if;

  v_is_hand := public.batata_shipping_method_is_hand(v_ord.shipping_method)
    or v_ship in (
      'pickup', 'levantamento',
      'levantamento em mao', 'levantamento em mão'
    );
  if not v_is_hand then
    return jsonb_build_object(
      'ok', false,
      'error', 'not_hand_delivery',
      'shipping_method', v_ord.shipping_method
    );
  end if;

  if lower(trim(coalesce(v_ord.status, ''))) = 'enviado' then
    return jsonb_build_object(
      'ok', true,
      'order_id', v_ord.id,
      'status', v_ord.status,
      'shipped_at', v_ord.shipped_at,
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

  begin
    perform set_config('batata.allow_order_status_transition', '1', true);
  exception when others then null;
  end;
  begin
    perform set_config('batata.allow_internal_order_cols', '1', true);
  exception when others then null;
  end;

  update public.orders
  set status = 'enviado',
      shipped_at = coalesce(shipped_at, timezone('utc', now()))
  where id = v_ord.id;

  select * into v_ord from public.orders where id = p_order_id;

  return jsonb_build_object(
    'ok', true,
    'order_id', v_ord.id,
    'status', v_ord.status,
    'shipped_at', v_ord.shipped_at
  );
end;
$function$;

REVOKE ALL ON FUNCTION public.batata_seller_mark_hand_enviado(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.batata_seller_mark_hand_enviado(uuid)
  TO authenticated, service_role;
