-- C1-296 — Correção integral segurança + comércio (PROD-first, BATATA).
-- Mínimo, sem enfraquecer hardening. Sem segredos.
-- Itens: KPI invoker; selo stripe_dispute_status; REVOKE TRUNCATE/TRIGGER/REFERENCES;
-- gate comprável (draft / auto-compra / marketplace); expiry_reason; lives.viewer_count;
-- seller_helpers INSERT; guest_session_create; URL host chat; hub_profiles_public.full_name;
-- live_purchase_broadcast; ensure_seguro_fleaber_paid_message; validate_delivery fail-closed;
-- product_offers freeze; purge guest sessions; storage seller-trade-docs; higiene holds.

begin;


-- =============================================================================
-- 1. orders_commercial_kpi — security_invoker (289 recreate sem WITH repôs definer)
--    ALTER preserva SELECT/filtro/grants actuais (colunas explícitas em PROD).
-- =============================================================================
alter view public.orders_commercial_kpi set (security_invoker = true);


-- =============================================================================
-- 2. orders.stripe_dispute_status — selado para JWT (service_role/postgres passam)
-- =============================================================================
CREATE OR REPLACE FUNCTION public.batata_orders_guard_money_columns()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  jwt_role text := coalesce(
    current_setting('request.jwt.claim.role', true),
    current_setting('role', true),
    ''
  );
BEGIN
  -- Allow service_role / postgres / supabase_admin full writes
  IF jwt_role IN ('service_role', 'postgres', 'supabase_admin') THEN
    RETURN NEW;
  END IF;
  IF current_user IN ('postgres', 'supabase_admin', 'service_role') THEN
    RETURN NEW;
  END IF;

  -- Authenticated/anon: freeze financial identity fields
  IF TG_OP = 'UPDATE' THEN
    NEW.amount_paid_cents := OLD.amount_paid_cents;
    NEW.price_total := OLD.price_total;
    NEW.stripe_payment_intent_id := OLD.stripe_payment_intent_id;
    NEW.stripe_checkout_session_id := OLD.stripe_checkout_session_id;
    NEW.stripe_refund_id := OLD.stripe_refund_id;
    NEW.shipping_cents_charged := OLD.shipping_cents_charged;
    NEW.contract_unit_cents := OLD.contract_unit_cents;
    NEW.contract_qty := OLD.contract_qty;
    NEW.stock_units_applied := OLD.stock_units_applied;
    -- C1-296: disputa Stripe só via service_role / webhook (não JWT)
    NEW.stripe_dispute_status := OLD.stripe_dispute_status;
    -- status transitions to pago/cancelado by clients are blocked here too
    -- (settle path uses service_role). Allow non-money status edits only if
    -- not jumping into paid without PI proof.
    IF lower(coalesce(NEW.status, '')) IN ('pago', 'paid')
       AND lower(coalesce(OLD.status, '')) NOT IN ('pago', 'paid') THEN
      IF coalesce(NEW.stripe_payment_intent_id, OLD.stripe_payment_intent_id, '') = ''
         AND coalesce(NEW.stripe_checkout_session_id, OLD.stripe_checkout_session_id, '') = '' THEN
        RAISE EXCEPTION 'batata_orders_guard: cannot mark pago without Stripe proof';
      END IF;
      -- Client JWT cannot mark pago — settle is server-side
      NEW.status := OLD.status;
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;


-- 2b. NOTA: batata_orders_guard_money_columns é SECURITY DEFINER e testa
--     current_user IN ('postgres',...) → dentro do definer current_user = owner, logo o
--     guard retorna sempre cedo (no-op para JWT). Não se altera essa lógica aqui (activar
--     congelamento de todas as colunas de dinheiro pode partir RPCs begin/settle com JWT).
--     Selo efectivo só para stripe_dispute_status: trigger SECURITY INVOKER (current_user
--     = papel do chamador; webhook service_role / RPC definer / postgres passam).
create or replace function public.batata_orders_guard_dispute_status()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if current_user not in ('authenticated', 'anon') then
    return NEW;
  end if;
  if TG_OP = 'INSERT' then
    NEW.stripe_dispute_status := null;
  elsif NEW.stripe_dispute_status is distinct from OLD.stripe_dispute_status then
    NEW.stripe_dispute_status := OLD.stripe_dispute_status;
  end if;
  return NEW;
end;
$$;

drop trigger if exists trg_batata_orders_guard_dispute_status on public.orders;
create trigger trg_batata_orders_guard_dispute_status
  before insert or update of stripe_dispute_status on public.orders
  for each row execute function public.batata_orders_guard_dispute_status();

-- =============================================================================
-- 3. REVOKE TRUNCATE/TRIGGER/REFERENCES a anon/authenticated
-- =============================================================================
revoke all on table public.ops_finance_quarantine from anon, authenticated;
revoke truncate, trigger, references on table public.live_bag_shipping_quotes
  from anon, authenticated;


-- =============================================================================
-- 4. Gate comprável: draft / auto-compra / marketplace (sem live_item nem reserva)
-- =============================================================================
create or replace function public.batata_commerce_product_buyable_gate(
  p_product_id uuid,
  p_buyer_id uuid,
  p_live_item_id uuid default null,
  p_reservation_request_id uuid default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_seller uuid;
  v_draft boolean;
  v_listed boolean;
  v_live_ok boolean := false;
begin
  if p_product_id is null then
    return jsonb_build_object('ok', false, 'error', 'missing_product');
  end if;

  select p.seller_id,
         coalesce(p.is_draft, false),
         coalesce(p.list_on_marketplace, false)
    into v_seller, v_draft, v_listed
  from public.products p
  where p.id = p_product_id;

  if not found then
    return jsonb_build_object('ok', false, 'error', 'product_not_found');
  end if;

  if v_draft then
    return jsonb_build_object('ok', false, 'error', 'product_draft', 'product_id', p_product_id);
  end if;

  if p_buyer_id is not null and v_seller is not distinct from p_buyer_id then
    return jsonb_build_object('ok', false, 'error', 'self_purchase_forbidden', 'product_id', p_product_id);
  end if;

  -- live_item só conta se pertencer mesmo a este produto (não confiar no cliente)
  if p_live_item_id is not null then
    select exists (
      select 1 from public.live_items li
      where li.id = p_live_item_id and li.product_id = p_product_id
    ) into v_live_ok;
  end if;

  if not v_live_ok and p_reservation_request_id is null and not v_listed then
    return jsonb_build_object('ok', false, 'error', 'product_not_listed', 'product_id', p_product_id);
  end if;

  return jsonb_build_object('ok', true);
end;
$$;

revoke all on function public.batata_commerce_product_buyable_gate(uuid, uuid, uuid, uuid)
  from public, anon, authenticated;
grant execute on function public.batata_commerce_product_buyable_gate(uuid, uuid, uuid, uuid)
  to service_role;


-- begin: copiado do DEF PROD + gate no loop de stock (antes de attempt/orders)
CREATE OR REPLACE FUNCTION public.batata_commerce_checkout_begin(p_lines jsonb, p_shipping_method text, p_payment_rail text, p_delivery jsonb DEFAULT '{}'::jsonb, p_live_id uuid DEFAULT NULL::uuid, p_client_idempotency_key text DEFAULT NULL::text, p_confirm_remainder boolean DEFAULT false, p_guest_token text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_actor jsonb;
  v_buyer uuid;
  v_guest uuid;
  v_mode text;
  v_rail text := lower(trim(coalesce(p_payment_rail, '')));
  v_ceiling interval;
  v_attempt public.commerce_checkout_attempts%rowtype;
  v_reval jsonb;
  v_lines jsonb;
  v_line jsonb;
  v_seller uuid;
  v_ship_cents int;
  v_items_cents int := 0;
  v_prot_cents int;
  v_total_cents int;
  v_expires timestamptz;
  v_order_ids uuid[] := array[]::uuid[];
  v_product_ids uuid[] := array[]::uuid[];
  v_pid uuid;
  v_liid uuid;
  v_req_id uuid;
  v_qty int;
  v_unit_cents int;
  v_line_cents int;
  v_check jsonb;
  v_guaranteed boolean;
  v_order_id uuid;
  v_hold_id uuid;
  v_excl_orders uuid[];
  v_pm text;
  v_sync jsonb;
  v_existing uuid;
  v_snap_at timestamptz;
  v_lock_row record;
  v_line_live_id uuid;
  v_idem text := nullif(trim(coalesce(p_client_idempotency_key, '')), '');
  v_gate jsonb;
begin

  -- ZIP207: begin pode selar checkout_attempt_id / contratos apesar de JWT authenticated
  perform set_config('batata.allow_internal_order_cols', '1', true);

  -- ZIP208C: rejeitar rails externos (APK antiga / PostgREST)
  if lower(trim(coalesce(p_payment_rail, ''))) is distinct from 'stripe' then
    return jsonb_build_object(
      'ok', false,
      'error', 'off_platform_disabled',
      'message', 'Pagamento fora da Fleaber já não está disponível.'
    );
  end if;

v_actor := public.batata_commerce_resolve_checkout_actor(p_guest_token);
  if coalesce((v_actor->>'ok')::boolean, false) is not true then
    return v_actor;
  end if;
  v_mode := v_actor->>'mode';
  v_buyer := nullif(v_actor->>'buyer_id', '')::uuid;
  v_guest := nullif(v_actor->>'guest_session_id', '')::uuid;
  if v_buyer is null and v_guest is null then
    return jsonb_build_object('ok', false, 'error', 'identity_required');
  end if;
  -- Phase 6.5.1: gate on original client lines (before revalidate can alter them)
  for v_line in select * from jsonb_array_elements(coalesce(p_lines, '[]'::jsonb))
  loop
    v_req_id := nullif(trim(coalesce(v_line->>'reservation_request_id', '')), '')::uuid;
    if v_req_id is not null then
      if not public.batata_commerce_reservation_usable_by_actor(
           v_req_id, v_buyer, v_guest
         ) then
        return jsonb_build_object(
          'ok', false,
          'error', 'reservation_not_authorized',
          'reservation_request_id', v_req_id,
          'message', 'reservation_id_alone_does_not_authorize_checkout'
        );
      end if;
    end if;
  end loop;
  if v_rail not in ('stripe', 'off_platform', 'ifthenpay') then
    return jsonb_build_object('ok', false, 'error', 'invalid_payment_rail');
  end if;
  if v_rail = 'ifthenpay' then
    return jsonb_build_object(
      'ok', false,
      'error', 'ifthenpay_integration_pending',
      'message', 'Architecturally prepared; external Ifthenpay integration not enabled'
    );
  end if;
  v_ceiling := case when v_rail = 'off_platform' then interval '15 minutes'
                    when v_rail = 'ifthenpay' then interval '15 minutes'
                    else interval '30 minutes' end;
  if v_idem is not null then
    perform pg_advisory_xact_lock(
      hashtext(
        'uc_checkout_idem:'
        || coalesce(v_buyer::text, '')
        || ':'
        || coalesce(v_guest::text, '')
        || ':'
        || v_idem
      )
    );
  end if;
  if v_idem is not null then
    if v_buyer is not null then
      select id into v_existing
      from public.commerce_checkout_attempts
      where buyer_id = v_buyer
        and client_idempotency_key = v_idem
        and status in ('drafted', 'payment_started_valid', 'payment_processing')
        and expires_at > timezone('utc', now())
      order by created_at desc limit 1;
    else
      select id into v_existing
      from public.commerce_checkout_attempts
      where guest_session_id = v_guest
        and client_idempotency_key = v_idem
        and status in ('drafted', 'payment_started_valid', 'payment_processing')
        and expires_at > timezone('utc', now())
      order by created_at desc limit 1;
    end if;
    if v_existing is not null then
      return public.batata_commerce_checkout_reuse_response(v_existing, v_mode);
    end if;
  end if;
  v_reval := public.batata_commerce_checkout_revalidate(
    p_lines, p_shipping_method, null::uuid, p_guest_token, p_delivery
  );
  if coalesce((v_reval->>'ok')::boolean, false) is not true then
    return v_reval;
  end if;
  if coalesce((v_reval->>'all_unavailable')::boolean, false) then
    return jsonb_build_object('ok', false, 'error', 'all_unavailable', 'revalidation', v_reval);
  end if;
  if coalesce((v_reval->>'bag_changed')::boolean, false)
     and not coalesce(p_confirm_remainder, false) then
    return jsonb_build_object(
      'ok', false,
      'error', 'bag_changed_confirmation_required',
      'revalidation', v_reval
    );
  end if;
  v_lines := v_reval->'available_lines';
  v_seller := nullif(v_reval->>'seller_id', '')::uuid;

  -- C7-F-023/F-007 (ZIP207): férias do seller derivado da revalidação (não p_seller_id)
  if coalesce(auth.role(), '') is distinct from 'service_role'
     and v_seller is not null then
    if exists (
      select 1 from public.profiles pr
      where pr.id = v_seller
        and coalesce(pr.vacation_mode, false) = true
    ) then
      return jsonb_build_object('ok', false, 'error', 'seller_on_vacation');
    end if;
  end if;

  v_ship_cents := coalesce((v_reval->'quote'->>'shipping_cents')::int, 0);
  v_items_cents := coalesce((v_reval->'quote'->>'items_cents')::int, 0);
  v_prot_cents := coalesce((v_reval->'quote'->>'protection_fee_cents')::int, 0);
  v_total_cents := coalesce((v_reval->'quote'->>'total_cents')::int, 0);
  v_expires := timezone('utc', now()) + v_ceiling;
  v_pm := case when v_rail = 'stripe' then 'Pagamento na App'
               else 'Pagamento Direto ao Vendedor (MB WAY/Transf)' end;
  v_sync := public.batata_commerce_checkout_sync_lines_under_locks(
    v_lines, v_buyer, v_guest, p_shipping_method
  );
  if coalesce((v_sync->>'ok')::boolean, false) is not true then
    return jsonb_build_object(
      'ok', false,
      'error', coalesce(v_sync->>'error', 'reservation_lock_sync_failed'),
      'detail', v_sync
    );
  end if;
  v_lines := v_sync->'lines';
  v_items_cents := coalesce((v_sync->>'items_cents')::int, v_items_cents);
  -- ZIP 144.3: portes DPD (peso/produto) — NÃO herdar flat 350¢ do sync legado
  begin
    v_ship_cents := public.batata_commerce_quote_shipping_cents(
      p_shipping_method,
      v_lines,
      p_delivery
    );
  exception when others then
    -- C1 mission · P1-D3-003: fail-closed (nunca herdar sync legado)
    return jsonb_build_object(
      'ok', false,
      'error', 'shipping_quote_failed',
      'message', left(SQLERRM, 180)
    );
  end;

  -- C244 / C243-F-019/020: carrier/DPD must not seal with shipping_cents=0
  -- unless server GUC batata.free_shipping_sealed=1 (never trust client flag).
  if coalesce(v_ship_cents, 0) = 0
     and not public.batata_shipping_method_is_hand(p_shipping_method)
     and coalesce(current_setting('batata.free_shipping_sealed', true), '')
         is distinct from '1'
  then
    return jsonb_build_object(
      'ok', false,
      'error', 'shipping_cents_required',
      'message', 'carrier_shipping_cannot_be_zero'
    );
  end if;

  -- E49: pagamento directo (off_platform) = sem Seguro Fleaber (contrato app B2)
  if v_rail = 'off_platform' then
    v_prot_cents := 0;
  else
    v_prot_cents := public.batata_commerce_protection_fee_cents(
      v_items_cents, v_ship_cents
    );
  end if;
  v_total_cents := v_items_cents + v_ship_cents + v_prot_cents;
  for v_line in select * from jsonb_array_elements(v_lines)
  loop
    v_pid := (v_line->>'product_id')::uuid;
    if v_pid is not null and not (v_pid = any (v_product_ids)) then
      v_product_ids := array_append(v_product_ids, v_pid);
    end if;
  end loop;
  for v_lock_row in select unnest(v_product_ids) as pid order by 1
  loop
    perform pg_advisory_xact_lock(hashtext(v_lock_row.pid::text || ':checkout_stock'));
    perform 1 from public.products p where p.id = v_lock_row.pid for update;
  end loop;
  for v_line in select * from jsonb_array_elements(v_lines)
  loop
    v_pid := (v_line->>'product_id')::uuid;
    begin
      v_qty := public.batata_commerce_parse_line_qty(v_line);
    exception when others then
      raise exception 'invalid_quantity';
    end;
    v_req_id := nullif(v_line->>'reservation_request_id', '')::uuid;
    if v_req_id is not null then
      if not public.batata_commerce_reservation_usable_by_actor(
           v_req_id, v_buyer, v_guest
         ) then
        return jsonb_build_object(
          'ok', false,
          'error', 'reservation_not_authorized',
          'reservation_request_id', v_req_id,
          'message', 'reservation_id_alone_does_not_authorize_checkout'
        );
      end if;
    end if;
    select array_agg(o.id) into v_excl_orders
    from public.orders o
    where o.buyer_id is not distinct from v_buyer
      and o.product_id = v_pid
      and lower(trim(coalesce(o.status, ''))) in (
        'reserva_pendente', 'pendente', 'aguarda_pagamento',
        'aguarda_confirmacao', 'reservado'
      );
    -- C1-296: draft / auto-compra / marketplace-only
    v_gate := public.batata_commerce_product_buyable_gate(
      v_pid, v_buyer, nullif(v_line->>'live_item_id', '')::uuid, v_req_id
    );
    if coalesce((v_gate->>'ok')::boolean, false) is not true then
      return v_gate;
    end if;
    v_check := public.batata_commerce_line_availability(
      v_pid, v_qty, v_buyer, case when v_mode = 'guest' then null else v_req_id end, v_excl_orders
    );
    if not coalesce((v_check->>'available')::boolean, false) then
      return jsonb_build_object(
        'ok', false,
        'error', 'stock_race_lost',
        'product_id', v_pid,
        'revalidation', public.batata_commerce_checkout_revalidate(
    p_lines, p_shipping_method, v_seller, p_guest_token, p_delivery
  )
      );
    end if;
  end loop;
  v_snap_at := case
    when coalesce(nullif(trim(p_delivery->>'line1'), ''), '') <> ''
      or coalesce(nullif(trim(p_delivery->>'recipient_name'), ''), '') <> ''
    then timezone('utc', now())
    else null
  end;
  begin
    insert into public.commerce_checkout_attempts (
      buyer_id, guest_session_id, seller_id, payment_rail, status,
      shipping_method, items_cents, shipping_cents, protection_fee_cents, total_cents,
      live_id, client_idempotency_key, expires_at,
      delivery_recipient_name, delivery_line1, delivery_line2, delivery_postal_code,
      delivery_city, delivery_country, delivery_phone,
      delivery_point_ref, delivery_point_provider, delivery_point_label,
      delivery_snapshot_at
    ) values (
      v_buyer, v_guest, v_seller, v_rail, 'payment_started_valid',
      p_shipping_method, v_items_cents, v_ship_cents, v_prot_cents, v_total_cents,
      p_live_id, v_idem, v_expires,
      nullif(trim(p_delivery->>'recipient_name'), ''),
      nullif(trim(p_delivery->>'line1'), ''),
      nullif(trim(p_delivery->>'line2'), ''),
      nullif(trim(p_delivery->>'postal_code'), ''),
      nullif(trim(p_delivery->>'city'), ''),
      nullif(trim(p_delivery->>'country'), ''),
      nullif(trim(p_delivery->>'phone'), ''),
      nullif(trim(coalesce(nullif(p_delivery->>'delivery_point_ref',''), p_delivery->>'point_ref')), ''),
      case
        when lower(trim(coalesce(nullif(p_delivery->>'delivery_point_provider',''), p_delivery->>'point_provider', ''))) in ('dpd','pickup','pudo','shop_to_shop','s2s')
          then 'dpd_pickup'
        else nullif(trim(coalesce(nullif(p_delivery->>'delivery_point_provider',''), p_delivery->>'point_provider')), '')
      end,
      nullif(trim(coalesce(nullif(p_delivery->>'delivery_point_label',''), p_delivery->>'point_label')), ''),
      v_snap_at
    ) returning * into v_attempt;
  exception when unique_violation then
    if v_buyer is not null then
      select id into v_existing
      from public.commerce_checkout_attempts
      where buyer_id = v_buyer and client_idempotency_key = v_idem
      order by created_at desc limit 1;
    else
      select id into v_existing
      from public.commerce_checkout_attempts
      where guest_session_id = v_guest and client_idempotency_key = v_idem
      order by created_at desc limit 1;
    end if;
    return public.batata_commerce_checkout_reuse_response(v_existing, v_mode);
  end;
  for v_line in select * from jsonb_array_elements(v_lines)
  loop
    v_pid := (v_line->>'product_id')::uuid;
    v_liid := nullif(v_line->>'live_item_id', '')::uuid;
    v_req_id := nullif(v_line->>'reservation_request_id', '')::uuid;
    if v_req_id is not null then
      if not public.batata_commerce_reservation_usable_by_actor(
           v_req_id, v_buyer, v_guest
         ) then
        return jsonb_build_object(
          'ok', false,
          'error', 'reservation_not_authorized',
          'reservation_request_id', v_req_id,
          'message', 'reservation_id_alone_does_not_authorize_checkout'
        );
      end if;
    end if;
    begin
      v_qty := public.batata_commerce_parse_line_qty(v_line);
    exception when others then
      raise exception 'invalid_quantity';
    end;
    v_unit_cents := coalesce((v_line->>'unit_cents')::int, 0);
    v_line_cents := coalesce((v_line->>'line_cents')::int, v_unit_cents * v_qty);
    v_guaranteed := coalesce((v_line->>'guaranteed')::boolean, false) and v_mode = 'authenticated';
    v_line_live_id := p_live_id;
    if v_liid is not null then
      select live_id into v_line_live_id from public.live_items where id = v_liid;
      v_line_live_id := coalesce(v_line_live_id, p_live_id);
    end if;
    insert into public.orders (
      product_id, buyer_id, seller_id, price_total, shipping_method, payment_method,
      status, is_reservation, quantity, live_id, live_item_id,
      checkout_attempt_id, guest_session_id,
      delivery_recipient_name, delivery_line1, delivery_line2, delivery_postal_code,
      delivery_city, delivery_country, delivery_phone,
      delivery_point_ref, delivery_point_provider, delivery_point_label,
      delivery_snapshot_at
    ) values (
      v_pid, v_buyer, v_seller,
      (v_line_cents::numeric / 100.0),
      p_shipping_method, v_pm,
      'reserva_pendente', false, v_qty, v_line_live_id, v_liid,
      v_attempt.id, v_guest,
      v_attempt.delivery_recipient_name, v_attempt.delivery_line1, v_attempt.delivery_line2,
      v_attempt.delivery_postal_code, v_attempt.delivery_city, v_attempt.delivery_country,
      v_attempt.delivery_phone, v_attempt.delivery_point_ref, v_attempt.delivery_point_provider,
      v_attempt.delivery_point_label, v_attempt.delivery_snapshot_at
    ) returning id into v_order_id;
    v_order_ids := array_append(v_order_ids, v_order_id);
    insert into public.commerce_checkout_holds (
      attempt_id, buyer_id, guest_session_id, seller_id, product_id, live_item_id,
      reservation_request_id, quantity, covers_guaranteed, status, expires_at
    ) values (
      v_attempt.id, v_buyer, v_guest, v_seller, v_pid, v_liid,
      v_req_id, v_qty, v_guaranteed, 'active', v_expires
    ) returning id into v_hold_id;
    if v_req_id is not null then
      update public.live_reservation_requests lrr
      set notes = trim(both ' |' from (
            coalesce(nullif(trim(lrr.notes), ''), '')
            || case when coalesce(lrr.notes, '') = '' then '' else ' | ' end
            || 'stripe_checkout:' || v_order_id::text
            || ' | checkout_attempt:' || v_attempt.id::text
          )),
          updated_at = timezone('utc', now())
      where lrr.id = v_req_id
        and (
          (v_buyer is not null and lrr.buyer_id = v_buyer)
          or (v_guest is not null and lrr.guest_session_id = v_guest)
        );
    end if;
  end loop;
    -- ZIP 144.3: selar peso + shipping_cents_charged (CPI/settle usam o mesmo selo)
  perform public.batata_commerce_seal_attempt_orders_shipping(v_attempt.id);
update public.commerce_checkout_attempts
  set status = 'payment_processing',
      updated_at = timezone('utc', now())
  where id = v_attempt.id
  returning * into v_attempt;
  return jsonb_build_object(
    'ok', true,
    'mode', v_mode,
    'checkout_attempt_id', v_attempt.id,
    'status', v_attempt.status,
    'items_cents', v_attempt.items_cents,
    'shipping_cents', v_attempt.shipping_cents,
    'protection_fee_cents', v_attempt.protection_fee_cents,
    'total_cents', v_attempt.total_cents,
    'expires_at', v_attempt.expires_at,
    'order_ids', to_jsonb(v_order_ids),
    'payment_rail', v_attempt.payment_rail
  );
end;
$function$;


-- available: rejeita rascunho (sem buyer/live aqui; auto-compra e marketplace no begin)
CREATE OR REPLACE FUNCTION public.batata_product_checkout_available(p_product_id uuid, p_exclude_order_id uuid, p_need_qty integer, p_exclude_order_ids uuid[] DEFAULT NULL::uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_stock int;
  v_held int;
  v_avail int;
  v_need int := greatest(coalesce(p_need_qty, 1), 1);
  v_excl uuid[] := coalesce(p_exclude_order_ids, array[]::uuid[]);
  v_sold boolean;
  v_draft boolean;
begin
  if p_product_id is null then
    return jsonb_build_object('ok', false, 'error', 'missing_product');
  end if;

  perform pg_advisory_xact_lock(hashtext(p_product_id::text || ':checkout_stock'));

  select p.quantity, coalesce(p.is_sold, false), coalesce(p.is_draft, false)
  into v_stock, v_sold, v_draft
  from public.products p
  where p.id = p_product_id
  for update;

  if v_stock is null then
    return jsonb_build_object('ok', false, 'error', 'product_not_found');
  end if;

  if v_draft then
    return jsonb_build_object(
      'ok', false,
      'error', 'product_draft',
      'stock', v_stock,
      'held', 0,
      'available', 0,
      'need', v_need
    );
  end if;

  if v_sold then
    return jsonb_build_object(
      'ok', false,
      'error', 'product_sold',
      'stock', v_stock,
      'held', 0,
      'available', 0,
      'need', v_need
    );
  end if;

  if p_exclude_order_id is not null
     and not (p_exclude_order_id = any (v_excl)) then
    v_excl := array_append(v_excl, p_exclude_order_id);
  end if;

  v_held := public.batata_product_held_qty(p_product_id, null, v_excl);
  v_avail := greatest(v_stock - v_held, 0);

  return jsonb_build_object(
    'ok', v_avail >= v_need,
    'stock', v_stock,
    'held', v_held,
    'available', v_avail,
    'need', v_need
  );
end;
$function$;


-- =============================================================================
-- 5. orders.expiry_reason — cliente (authenticated/anon) não escreve.
--    Trigger SECURITY INVOKER: current_user = papel do chamador (RPC definer = postgres → permitido).
-- =============================================================================
create or replace function public.batata_orders_guard_expiry_reason()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if current_user not in ('authenticated', 'anon') then
    return NEW;
  end if;
  if TG_OP = 'INSERT' then
    NEW.expiry_reason := null;
  elsif NEW.expiry_reason is distinct from OLD.expiry_reason then
    NEW.expiry_reason := OLD.expiry_reason;
  end if;
  return NEW;
end;
$$;

drop trigger if exists trg_batata_orders_guard_expiry_reason on public.orders;
create trigger trg_batata_orders_guard_expiry_reason
  before insert or update of expiry_reason on public.orders
  for each row execute function public.batata_orders_guard_expiry_reason();

-- =============================================================================
-- 6. lives.viewer_count — cliente não escreve (batata_live_viewer_ping é definer → permitido)
-- =============================================================================
create or replace function public.batata_lives_guard_viewer_count()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if current_user not in ('authenticated', 'anon') then
    return NEW;
  end if;
  if TG_OP = 'INSERT' then
    NEW.viewer_count := 0;
  elsif NEW.viewer_count is distinct from OLD.viewer_count then
    NEW.viewer_count := OLD.viewer_count;
  end if;
  return NEW;
end;
$$;

drop trigger if exists trg_batata_lives_guard_viewer_count on public.lives;
create trigger trg_batata_lives_guard_viewer_count
  before insert or update of viewer_count on public.lives
  for each row execute function public.batata_lives_guard_viewer_count();

-- =============================================================================
-- 7. seller_helpers INSERT cliente → pending + active=false (aceitar só pelo helper)
-- =============================================================================
create or replace function public.batata_seller_helpers_force_pending_insert()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if current_user in ('authenticated', 'anon') then
    NEW.invitation_status := 'pending';
    NEW.active := false;
    NEW.responded_at := null;
  end if;
  return NEW;
end;
$$;

drop trigger if exists batata_seller_helpers_force_pending_insert_tg on public.seller_helpers;
create trigger batata_seller_helpers_force_pending_insert_tg
  before insert on public.seller_helpers
  for each row execute function public.batata_seller_helpers_force_pending_insert();


-- 8. guest_session_create: rejeita auth.uid() not null
CREATE OR REPLACE FUNCTION public.batata_commerce_guest_session_create(p_ttl_seconds integer DEFAULT 86400)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_id uuid := gen_random_uuid();
  v_token text;
  v_hash text;
  v_ttl int := least(greatest(coalesce(p_ttl_seconds, 86400), 900), 86400);
  v_exp timestamptz;
  v_recent int := 0;
  v_ip_recent int := 0;
  v_headers text;
  v_ip text := null;
  -- 282: global 16/10min (was 32); per-IP 5/10min (was 10)
  v_global_cap int := 16;
  v_ip_cap int := 5;
begin
  -- C1-296: sessão guest só para anónimos (JWT com user não cria guest)
  if auth.uid() is not null then
    return jsonb_build_object('ok', false, 'error', 'guest_session_requires_anonymous');
  end if;
  begin
    v_headers := current_setting('request.headers', true);
  exception when others then
    v_headers := null;
  end;

  if v_headers is not null and length(v_headers) > 2 then
    begin
      v_ip := nullif(
        lower(trim(split_part(
          coalesce(
            (v_headers::json ->> 'x-forwarded-for'),
            (v_headers::json ->> 'cf-connecting-ip'),
            (v_headers::json ->> 'x-real-ip'),
            ''
          ),
          ',',
          1
        ))),
        ''
      );
      if v_ip is not null then
        v_ip := left(v_ip, 64);
      end if;
    exception when others then
      v_ip := null;
    end;
  end if;

  select count(*)::int into v_recent
  from public.commerce_guest_sessions g
  where g.created_at > timezone('utc', now()) - interval '10 minutes';

  if v_recent >= v_global_cap then
    return jsonb_build_object('ok', false, 'error', 'guest_session_rate_limited', 'scope', 'global');
  end if;

  if v_ip is not null then
    select count(*)::int into v_ip_recent
    from public.commerce_guest_sessions g
    where g.created_at > timezone('utc', now()) - interval '10 minutes'
      and g.client_ip = v_ip;
    if v_ip_recent >= v_ip_cap then
      return jsonb_build_object('ok', false, 'error', 'guest_session_rate_limited', 'scope', 'ip');
    end if;
  end if;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  v_hash := encode(extensions.digest(v_token, 'sha256'), 'hex');
  v_exp := timezone('utc', now()) + make_interval(secs => v_ttl);

  insert into public.commerce_guest_sessions (id, token_hash, expires_at, client_ip)
  values (v_id, v_hash, v_exp, v_ip);

  return jsonb_build_object(
    'ok', true,
    'guest_session_id', v_id,
    'guest_token', v_token,
    'expires_at', v_exp,
    'ip_bound', (v_ip is not null)
  );
end;
$function$;


-- 9. Chat URL guards: host via batata_storage_url_host_ok (sem staging hard-coded)
CREATE OR REPLACE FUNCTION public.batata_chat_messages_guard_image_url()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_raw text;
  v_json jsonb;
  v_kind text;
  v_url text;
  v_path text;
  v_notes text;
  v_label text;
  v_display text;
  v_order uuid;
  v_buyer uuid;
  v_prefix text;
begin
  v_raw := coalesce(NEW.text, '');
  if position('FLEABER_JSON_V1:' in v_raw) = 0 then
    return NEW;
  end if;
  begin
    v_json := (regexp_replace(v_raw, '^.*?FLEABER_JSON_V1:', ''))::jsonb;
  exception when others then
    return NEW;
  end;
  v_kind := lower(trim(coalesce(v_json->>'kind', '')));

  if v_kind = 'chat_image' then
    v_url := public.batata_storage_url_path_canonical(coalesce(v_json->>'url', ''));
    if v_url <> '' then
      if v_url like '%/object/public/%' or v_url like 'javascript:%' or v_url like 'data:%'
         or v_url like '%..%' or v_url like '%25%2e%2e%' then
        raise exception 'chat_system_card_url_denied' using errcode = '23514';
      end if;
      if not public.batata_storage_url_host_ok(v_url) then
        raise exception 'chat_system_card_url_denied' using errcode = '23514';
      end if;
      if v_url not like '%/object/sign/%'
         and v_url not like '%/object/authenticated/%' then
        raise exception 'chat_system_card_url_denied' using errcode = '23514';
      end if;
    end if;
  end if;

  if v_kind = 'reservation_payment_submitted' then
    if v_json ? 'meta' or v_json ? 'rail' or v_json ? 'status' then
      raise exception 'chat_system_card_payload_forbidden' using errcode = '23514';
    end if;
    v_notes := coalesce(v_json->>'notes', '');
    if v_notes ~ '[<>]' or not public.batata_chat_client_notes_allowed(v_notes) then
      raise exception 'chat_system_card_notes_forbidden' using errcode = '23514';
    end if;
    begin
      v_order := nullif(trim(coalesce(v_json->>'order_id', '')), '')::uuid;
    exception when others then
      v_order := null;
    end;
    v_url := public.batata_storage_url_path_canonical(coalesce(v_json->>'proof_url', ''));
    if v_url <> '' then
      if v_url like '%/object/public/%' or v_url like 'javascript:%' or v_url like 'data:%'
         or v_url like '%..%' or position('%2e%2e' in v_url) > 0 then
        raise exception 'chat_system_card_url_denied' using errcode = '23514';
      end if;
      if v_url not like '%/object/sign/fleaber_private/%'
         and v_url not like '%/object/authenticated/fleaber_private/%'
         and v_url not like '%/object/fleaber_private/%' then
        raise exception 'chat_system_card_url_denied' using errcode = '23514';
      end if;
      if v_order is null then
        raise exception 'chat_system_card_url_denied' using errcode = '23514';
      end if;
      select buyer_id into v_buyer from public.orders where id = v_order;
      v_path := v_url;
      v_prefix := 'fleaber_private/order_proofs/' || coalesce(v_buyer::text, '')
        || '/' || v_order::text || '/';
      if v_buyer is null or position(v_prefix in v_path) = 0 then
        raise exception 'chat_system_card_url_denied' using errcode = '23514';
      end if;
      if v_path !~ ('fleaber_private/order_proofs/' || v_buyer::text || '/' || v_order::text || '/') then
        raise exception 'chat_system_card_url_denied' using errcode = '23514';
      end if;
    end if;
  end if;

  if v_kind = 'seguro_fleaber_paid' then
    v_label := coalesce(v_json->>'label', '');
    if not public.batata_chat_seguro_label_allowed(v_label) then
      raise exception 'chat_system_card_label_mismatch' using errcode = '23514';
    end if;
  end if;

  if v_kind = 'cancel_request_outcome' then
    v_display := coalesce(v_json->>'display', '');
    if public.batata_chat_payment_lie_text(v_display)
       or not public.batata_chat_client_notes_allowed(v_display) then
      raise exception 'chat_system_card_display_forbidden' using errcode = '23514';
    end if;
  end if;

  return NEW;
end;
$function$;

CREATE OR REPLACE FUNCTION public.batata_chat_messages_assert_json_card(p_chat_id uuid, p_sender_id uuid, p_text text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_raw text := public.batata_chat_strip_format_controls(
    replace(coalesce(p_text, ''), U&'\FEFF', '')
  );
  v_json jsonb;
  v_kind text;
  v_oid uuid;
  v_order_seller uuid;
  v_order_buyer uuid;
  v_order_status text;
  v_paid_cents int;
  v_pi text;
  v_refund text;
  v_order_total numeric;
  v_res_exp timestamptz;
  v_chat_a uuid;
  v_chat_b uuid;
  v_needs_order boolean;
  v_needs_paid boolean;
  v_captured boolean;
  v_payload_total numeric;
  v_payload_amount numeric;
  v_outcome text;
  v_bundle_id uuid;
  v_bundle_total numeric;
  v_offer_id uuid;
  v_offer_amount numeric;
  v_offer_status text;
  v_url text;
  v_path text;
  v_has_dispute boolean;
  v_has_review boolean;
  v_review_stars int;
  v_payload_stars int;
  v_label text;
  v_notes text;
  v_label_amount numeric;
begin
  if v_raw not like 'FLEABER_JSON_V1:%' then
    if public.batata_chat_strip_unicode_ws(v_raw) like '{%'
       or btrim(v_raw) like '{%' then
      raise exception 'chat_system_card_prefix_required' using errcode = '42501';
    end if;
    return;
  end if;

  begin
    v_json := substring(v_raw from length('FLEABER_JSON_V1:') + 1)::jsonb;
  exception when others then
    raise exception 'chat_system_card_invalid_json' using errcode = '23514';
  end;

  v_kind := lower(trim(coalesce(v_json->>'kind', '')));
  if v_kind = '' then
    raise exception 'chat_system_card_kind_required' using errcode = '23514';
  end if;

  if v_kind in (
    'marketplace_bag_paid', 'auto_feedback_generated',
    'raffle_prize', 'premio_rifa', 'order_paid'
  ) then
    raise exception 'chat_system_card_server_only' using errcode = '42501';
  end if;

  select c.user_a, c.user_b into v_chat_a, v_chat_b
  from public.chats c where c.id = p_chat_id;
  if not found then
    raise exception 'chat_system_card_chat_missing' using errcode = '23514';
  end if;
  if p_sender_id is distinct from v_chat_a and p_sender_id is distinct from v_chat_b then
    raise exception 'chat_system_card_not_participant' using errcode = '42501';
  end if;

  v_needs_order := v_kind in (
    'reservation_seller_confirmed_receipt', 'reservation_cancelled_by_seller',
    'bundle_reservation_cancelled_by_seller', 'reservation_order_shipped',
    'reservation_accepted', 'reservation_request_outcome', 'price_offer_outcome',
    'cancel_request_outcome', 'bundle_direct_payment_details',
    'order_direct_payment_details', 'bundle_buyer_confirmed_receipt',
    'reservation_payment_submitted', 'reservation_request',
    'reservation_order_completed', 'cancel_request', 'order_review_submitted',
    'seguro_fleaber_paid', 'price_offer', 'order_dispute_opened'
  );
  v_needs_paid := v_kind in (
    'seguro_fleaber_paid', 'reservation_order_shipped', 'reservation_order_completed',
    'reservation_seller_confirmed_receipt', 'bundle_buyer_confirmed_receipt'
  );

  begin
    v_oid := nullif(trim(coalesce(v_json->>'order_id', '')), '')::uuid;
  exception when others then
    v_oid := null;
  end;
  if v_needs_order and v_oid is null then
    raise exception 'chat_system_card_order_id_required' using errcode = '23514';
  end if;

  if v_oid is not null then
    select o.seller_id, o.buyer_id, o.status,
           coalesce(o.amount_paid_cents, 0),
           coalesce(o.stripe_payment_intent_id, ''),
           coalesce(o.stripe_refund_id, ''),
           o.price_total, o.reservation_expires_at
      into v_order_seller, v_order_buyer, v_order_status, v_paid_cents, v_pi, v_refund,
           v_order_total, v_res_exp
    from public.orders o where o.id = v_oid;
    if not found then
      raise exception 'chat_system_card_order_missing' using errcode = '23514';
    end if;
    if not (
      (v_order_seller is not distinct from v_chat_a and v_order_buyer is not distinct from v_chat_b)
      or (v_order_seller is not distinct from v_chat_b and v_order_buyer is not distinct from v_chat_a)
    ) then
      raise exception 'chat_system_card_order_chat_mismatch' using errcode = '23514';
    end if;

    v_captured := v_paid_cents > 0 or nullif(trim(v_pi), '') is not null;
    if v_needs_paid then
      if v_kind = 'seguro_fleaber_paid' then
        if not v_captured then
          raise exception 'chat_system_card_order_not_paid' using errcode = '23514';
        end if;
        begin
          v_payload_total := nullif(trim(coalesce(v_json->>'total', '')), '')::numeric;
        exception when others then
          v_payload_total := null;
        end;
        if v_payload_total is null
           or abs(v_payload_total - round(v_paid_cents::numeric / 100.0, 2)) > 0.02 then
          raise exception 'chat_system_card_total_mismatch' using errcode = '23514';
        end if;
        v_label := coalesce(v_json->>'label', '');
        if v_label ~* '(Seguro|PIX|MB\s*WAY|MBWAY|Compra paga|Transferência|Pagamento)' then
          if v_label ~ '\d' then
            begin
              v_label_amount := nullif(
                regexp_replace(v_label, '[^0-9,.]', '', 'g'),
                ''
              )::numeric;
            exception when others then
              v_label_amount := null;
            end;
            if v_label_amount is null
               or abs(v_label_amount - round(v_paid_cents::numeric / 100.0, 2)) > 0.05 then
              raise exception 'chat_system_card_label_mismatch' using errcode = '23514';
            end if;
          else
            -- keywords sem dígitos = mentira de método (AI P2-02)
            raise exception 'chat_system_card_label_mismatch' using errcode = '23514';
          end if;
        end if;
      elsif not (
        v_captured
        or lower(trim(coalesce(v_order_status, ''))) in (
          'pago', 'enviado', 'entregue', 'concluido',
          'pedido_devolucao', 'em_devolucao', 'devolucao_entregue',
          'disputa_devolucao_vendedor', 'devolvida'
        )
      ) then
        raise exception 'chat_system_card_order_not_paid' using errcode = '23514';
      end if;
    end if;

    if v_kind in ('order_direct_payment_details', 'bundle_direct_payment_details') then
      begin
        v_payload_amount := nullif(trim(coalesce(v_json->>'amount_eur', '')), '')::numeric;
      exception when others then
        v_payload_amount := null;
      end;
      if v_payload_amount is null
         or abs(v_payload_amount - coalesce(v_order_total, 0)) > 0.02 then
        raise exception 'chat_system_card_amount_mismatch' using errcode = '23514';
      end if;
    end if;

    if v_kind = 'reservation_payment_submitted' then
      v_notes := coalesce(v_json->>'notes', '');
      if public.batata_chat_payment_lie_text(v_notes) then
        raise exception 'chat_system_card_notes_forbidden' using errcode = '23514';
      end if;
      v_url := lower(trim(coalesce(v_json->>'proof_url', '')));
      if v_url <> '' then
        if v_url like 'javascript:%' or v_url like 'data:%' or v_url ~ '^//'
           or v_url ~ '[\n\r]' then
          raise exception 'chat_system_card_url_denied' using errcode = '23514';
        end if;
        if v_url ~ 'https?://.+/https?://' or v_url ~ '#https?://' then
          raise exception 'chat_system_card_url_denied' using errcode = '23514';
        end if;
        if v_url ~ '[?&][^#]*https?://' then
          raise exception 'chat_system_card_url_denied' using errcode = '23514';
        end if;
        if v_url like '%/object/public/%' then
          raise exception 'chat_system_card_url_denied' using errcode = '23514';
        end if;
        if not (
          public.batata_storage_url_host_ok(v_url) and (
            v_url like 'https://%/storage/v1/object/fleaber_private/%'
            or v_url like 'https://%/storage/v1/object/sign/fleaber_private/%'
          )
        ) then
          raise exception 'chat_system_card_url_denied' using errcode = '23514';
        end if;
      end if;
    end if;

    if v_kind = 'reservation_order_shipped'
       and lower(trim(coalesce(v_order_status, ''))) not in (
         'enviado', 'entregue', 'concluido', 'pedido_devolucao',
         'em_devolucao', 'devolucao_entregue', 'disputa_devolucao_vendedor', 'devolvida'
       ) then
      raise exception 'chat_system_card_status_mismatch' using errcode = '23514';
    end if;
    if v_kind = 'reservation_seller_confirmed_receipt'
       and lower(trim(coalesce(v_order_status, ''))) not in (
         'entregue', 'concluido', 'pedido_devolucao', 'em_devolucao',
         'devolucao_entregue', 'disputa_devolucao_vendedor', 'devolvida'
       ) then
      raise exception 'chat_system_card_status_mismatch' using errcode = '23514';
    end if;
    if v_kind = 'reservation_order_completed'
       and lower(trim(coalesce(v_order_status, ''))) <> 'concluido' then
      raise exception 'chat_system_card_status_mismatch' using errcode = '23514';
    end if;
    if v_kind in ('reservation_cancelled_by_seller', 'bundle_reservation_cancelled_by_seller')
       and lower(trim(coalesce(v_order_status, ''))) not in (
         'cancelado', 'cancelled', 'canceled'
       ) and nullif(trim(v_refund), '') is null then
      raise exception 'chat_system_card_status_mismatch' using errcode = '23514';
    end if;

    v_outcome := lower(trim(coalesce(v_json->>'outcome', '')));
    if v_kind = 'cancel_request_outcome' then
      if v_outcome not in ('accepted', 'rejected') then
        raise exception 'chat_system_card_outcome_invalid' using errcode = '23514';
      end if;
      if public.batata_chat_payment_lie_text(coalesce(v_json->>'display', '')) then
        raise exception 'chat_system_card_display_forbidden' using errcode = '23514';
      end if;
    end if;

    if v_kind = 'cancel_request_outcome' and v_outcome = 'accepted' then
      if lower(trim(coalesce(v_order_status, ''))) not in (
        'cancelado', 'cancelled', 'canceled'
      ) and nullif(trim(v_refund), '') is null then
        raise exception 'chat_system_card_cancel_not_refunded' using errcode = '23514';
      end if;
    end if;
    if v_kind = 'cancel_request_outcome' and v_outcome = 'rejected' then
      if lower(trim(coalesce(v_order_status, ''))) in (
        'cancelado', 'cancelled', 'canceled'
      ) or nullif(trim(v_refund), '') is not null then
        raise exception 'chat_system_card_status_mismatch' using errcode = '23514';
      end if;
    end if;

    if v_kind = 'reservation_request_outcome' then
      if v_outcome not in ('accepted', 'rejected') then
        raise exception 'chat_system_card_outcome_invalid' using errcode = '23514';
      end if;
    end if;

    if v_kind = 'reservation_request_outcome' and v_outcome = 'accepted' then
      if lower(trim(coalesce(v_order_status, ''))) not in (
        'reservado', 'aguarda_confirmacao', 'aguarda_pagamento', 'reserva_pendente'
      ) then
        raise exception 'chat_system_card_status_mismatch' using errcode = '23514';
      end if;
    end if;
    if v_kind = 'reservation_request_outcome' and v_outcome = 'rejected' then
      if lower(trim(coalesce(v_order_status, ''))) in (
        'reservado', 'aguarda_confirmacao', 'aguarda_pagamento', 'reserva_pendente', 'pago'
      ) then
        raise exception 'chat_system_card_status_mismatch' using errcode = '23514';
      end if;
    end if;

    if v_kind = 'order_dispute_opened' then
      select exists(
        select 1 from public.order_disputes d
        where d.order_id = v_oid
          and lower(coalesce(d.status, '')) is distinct from 'recusada'
      ) into v_has_dispute;
      if not coalesce(v_has_dispute, false) then
        raise exception 'chat_system_card_dispute_missing' using errcode = '23514';
      end if;
    end if;

    if v_kind = 'order_review_submitted' then
      select exists(
        select 1 from public.reviews r where r.order_id = v_oid
      ) into v_has_review;
      if not coalesce(v_has_review, false) then
        raise exception 'chat_system_card_review_missing' using errcode = '23514';
      end if;
      select coalesce(r.stars, 0) into v_review_stars
      from public.reviews r where r.order_id = v_oid
      order by r.created_at desc
      limit 1;
      begin
        v_payload_stars := nullif(trim(coalesce(v_json->>'stars', '')), '')::int;
      exception when others then
        v_payload_stars := null;
      end;
      if v_payload_stars is null or v_payload_stars is distinct from v_review_stars then
        raise exception 'chat_system_card_review_stars_mismatch' using errcode = '23514';
      end if;
    end if;

    if v_kind = 'reservation_accepted' then
      if lower(trim(coalesce(v_order_status, ''))) in (
        'pago', 'enviado', 'entregue', 'concluido'
      ) then
        raise exception 'chat_system_card_status_mismatch' using errcode = '23514';
      end if;
    end if;

    if v_kind = 'reservation_accepted' and v_res_exp is not null then
      begin
        if nullif(trim(coalesce(v_json->>'expires_at', '')), '')::timestamptz
           is distinct from v_res_exp then
          raise exception 'chat_system_card_expires_mismatch' using errcode = '23514';
        end if;
      exception when others then
        raise exception 'chat_system_card_expires_mismatch' using errcode = '23514';
      end;
    end if;

    if v_kind in (
      'reservation_seller_confirmed_receipt', 'reservation_cancelled_by_seller',
      'bundle_reservation_cancelled_by_seller', 'reservation_order_shipped',
      'reservation_accepted', 'reservation_request_outcome', 'price_offer_outcome',
      'cancel_request_outcome', 'bundle_direct_payment_details', 'order_direct_payment_details'
    ) and p_sender_id is distinct from v_order_seller then
      raise exception 'chat_system_card_seller_only' using errcode = '42501';
    end if;
    if v_kind in (
      'bundle_buyer_confirmed_receipt', 'reservation_payment_submitted',
      'reservation_request', 'reservation_order_completed', 'cancel_request',
      'order_review_submitted', 'seguro_fleaber_paid', 'price_offer'
    ) and p_sender_id is distinct from v_order_buyer then
      raise exception 'chat_system_card_buyer_only' using errcode = '42501';
    end if;
    if v_kind = 'order_dispute_opened'
       and p_sender_id is distinct from v_order_buyer
       and p_sender_id is distinct from v_order_seller then
      raise exception 'chat_system_card_party_only' using errcode = '42501';
    end if;
  end if;

  if v_kind = 'price_offer' then
    begin
      v_offer_id := nullif(trim(coalesce(v_json->>'offer_id', '')), '')::uuid;
    exception when others then
      v_offer_id := null;
    end;
    if v_offer_id is null then
      raise exception 'chat_system_card_offer_id_required' using errcode = '23514';
    end if;
    select po.amount, lower(trim(coalesce(po.status, '')))
      into v_offer_amount, v_offer_status
    from public.product_offers po where po.id = v_offer_id;
    if not found then
      raise exception 'chat_system_card_offer_missing' using errcode = '23514';
    end if;
    if v_offer_status not in ('pending', 'accepted') then
      raise exception 'chat_system_card_offer_status_mismatch' using errcode = '23514';
    end if;
    begin
      v_payload_amount := nullif(trim(coalesce(v_json->>'amount', '')), '')::numeric;
    exception when others then
      v_payload_amount := null;
    end;
    if v_payload_amount is null
       or abs(v_payload_amount - coalesce(v_offer_amount, 0)) > 0.02 then
      raise exception 'chat_system_card_offer_amount_mismatch' using errcode = '23514';
    end if;
  end if;

  if v_kind = 'price_offer_outcome' then
    v_outcome := lower(trim(coalesce(v_json->>'outcome', '')));
    if v_outcome not in ('accepted', 'rejected') then
      raise exception 'chat_system_card_outcome_invalid' using errcode = '23514';
    end if;
    begin
      v_offer_id := nullif(trim(coalesce(v_json->>'offer_id', '')), '')::uuid;
    exception when others then
      v_offer_id := null;
    end;
    if v_offer_id is null then
      raise exception 'chat_system_card_offer_id_required' using errcode = '23514';
    end if;
    v_outcome := lower(trim(coalesce(v_json->>'outcome', '')));
    select po.amount, lower(trim(coalesce(po.status, '')))
      into v_offer_amount, v_offer_status
    from public.product_offers po where po.id = v_offer_id;
    if not found then
      raise exception 'chat_system_card_offer_missing' using errcode = '23514';
    end if;
    if v_outcome = 'accepted' and v_offer_status is distinct from 'accepted' then
      raise exception 'chat_system_card_offer_status_mismatch' using errcode = '23514';
    end if;
    if v_outcome = 'rejected'
       and v_offer_status not in ('rejected', 'declined', 'cancelled', 'canceled', 'cancelado') then
      raise exception 'chat_system_card_offer_status_mismatch' using errcode = '23514';
    end if;
    begin
      v_payload_amount := nullif(trim(coalesce(v_json->>'amount', '')), '')::numeric;
    exception when others then
      v_payload_amount := null;
    end;
    if v_payload_amount is null
       or abs(v_payload_amount - coalesce(v_offer_amount, 0)) > 0.02 then
      raise exception 'chat_system_card_offer_amount_mismatch' using errcode = '23514';
    end if;
  end if;

  if v_kind = 'bundle_proposal' then
    begin
      v_bundle_id := nullif(trim(coalesce(v_json->>'bundle_id', '')), '')::uuid;
    exception when others then
      v_bundle_id := null;
    end;
    if v_bundle_id is null then
      raise exception 'chat_system_card_bundle_id_required' using errcode = '23514';
    end if;
    begin
      v_payload_total := nullif(trim(coalesce(v_json->>'total_eur', '')), '')::numeric;
    exception when others then
      v_payload_total := null;
    end;
    select b.total_eur into v_bundle_total from public.product_bundles b where b.id = v_bundle_id;
    if not found then
      raise exception 'chat_system_card_bundle_missing' using errcode = '23514';
    end if;
    if v_payload_total is null
       or abs(v_payload_total - coalesce(v_bundle_total, 0)) > 0.02 then
      raise exception 'chat_system_card_bundle_total_mismatch' using errcode = '23514';
    end if;
    -- product_ids no payload têm de bater com o conjunto (anti decoy)
    if v_json ? 'product_ids' then
      if (
        select coalesce(array_agg(x::text order by x::text), array[]::text[])
        from jsonb_array_elements_text(coalesce(v_json->'product_ids', '[]'::jsonb)) t(x)
      ) is distinct from (
        select coalesce(array_agg(x::text order by x::text), array[]::text[])
        from public.product_bundles b,
             unnest(coalesce(b.product_ids, array[]::uuid[])) as x
        where b.id = v_bundle_id
      ) then
        raise exception 'chat_system_card_bundle_products_mismatch' using errcode = '23514';
      end if;
    end if;
  end if;

  if v_kind = 'chat_image' then
    v_path := trim(coalesce(v_json->>'path', ''));
    if v_path = '' or v_path like '%..%' or position(chr(92) in v_path) > 0
       or v_path like '%\%%' then
      raise exception 'chat_system_card_path_denied' using errcode = '23514';
    end if;
    if v_path not like ('chat_uploads/' || p_sender_id::text || '/%') then
      raise exception 'chat_system_card_path_denied' using errcode = '23514';
    end if;
    v_url := lower(trim(coalesce(v_json->>'url', '')));
    if v_url <> '' then
      if v_url like 'javascript:%' or v_url like 'data:%' or v_url ~ '^//'
         or v_url ~ '[\n\r]' then
        raise exception 'chat_system_card_url_denied' using errcode = '23514';
      end if;
      if not public.batata_storage_url_host_ok(v_url) then
        raise exception 'chat_system_card_url_denied' using errcode = '23514';
      end if;
    end if;
  end if;

  if v_kind not in (
    'chat_image', 'bundle_proposal', 'bundle_direct_payment_details',
    'order_direct_payment_details', 'price_offer', 'price_offer_outcome',
    'reservation_accepted', 'reservation_request', 'reservation_request_outcome',
    'bundle_buyer_confirmed_receipt', 'cancel_request', 'cancel_request_outcome',
    'order_dispute_opened', 'order_review_submitted',
    'reservation_cancelled_by_seller', 'bundle_reservation_cancelled_by_seller',
    'reservation_order_completed', 'reservation_order_shipped',
    'reservation_payment_submitted', 'reservation_seller_confirmed_receipt',
    'seguro_fleaber_paid'
  ) then
    raise exception 'chat_system_card_kind_denied' using errcode = '42501';
  end if;
end;
$function$;


-- =============================================================================
-- 10. hub_profiles_public — full_name deixa de ser exposto (coluna mantida NULL:
--     4 views dependentes + Hub web publicado filtram/lêem full_name; DROP COLUMN
--     exigiria DROP CASCADE + redeploy Hub). handle/photo_url intactos.
--     WITH explícito: CREATE OR REPLACE sem WITH repõe reloptions.
-- =============================================================================
create or replace view public.hub_profiles_public
with (security_barrier = true, security_invoker = false)
as
 SELECT p.id,
    p.handle,
    NULL::text AS full_name,
    p.photo_url,
    p.location,
    p.is_live,
    p.next_live,
    p.last_live,
    p.total_lives,
    COALESCE(p.vacation_mode, false) AS vacation_mode,
    p.phone_verified_at IS NOT NULL AS phone_verified,
    COALESCE(p.external_payments_enabled, false) AS external_payments_enabled,
    COALESCE(vs.total_seguidores, 0::bigint)::integer AS follower_count,
    NULLIF(TRIM(BOTH FROM p.hub_bio), ''::text) AS hub_bio
   FROM profiles p
     LEFT JOIN v_seguidores_stats vs ON vs.profile_id = p.id
  WHERE p.hub_published = true AND p.handle IS NOT NULL AND TRIM(BOTH FROM p.handle) <> ''::text;


-- 11. live_purchase_broadcast: handle ou 'Um comprador' (sem full_name)
CREATE OR REPLACE FUNCTION public.batata_live_purchase_broadcast(p_live_id uuid, p_buyer_id uuid, p_live_item_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_seller uuid;
  v_name text;
  v_ref text;
  v_title text;
  v_label text;
  v_body text;
  v_paid boolean := false;
begin
  if p_live_id is null or p_buyer_id is null or p_live_item_id is null then
    return false;
  end if;

  select coalesce(l.seller_id, l.vendedor_id)
  into v_seller
  from public.lives l
  where l.id = p_live_id;

  if v_seller is null then
    return false;
  end if;

  -- JWT: buyer próprio OU seller/staff — e sempre com order paga do item
  if v_role = 'authenticated' and v_uid is not null then
    if v_uid is distinct from p_buyer_id
       and v_uid is distinct from v_seller
       and not public.batata_staff_has_permission(v_seller, 'can_manage_chat') then
      return false;
    end if;
  end if;

  select exists (
    select 1
    from public.orders o
    where o.buyer_id = p_buyer_id
      and o.live_item_id = p_live_item_id
      and o.live_id is not distinct from p_live_id
      and (
        coalesce(o.amount_paid_cents, 0) > 0
        or coalesce(nullif(trim(o.stripe_payment_intent_id), ''), '') <> ''
      )
      and lower(trim(coalesce(o.status, ''))) in (
        'pago', 'enviado', 'entregue', 'concluido', 'premio_rifa'
      )
  ) into v_paid;

  if not coalesce(v_paid, false) then
    return false;
  end if;

  select coalesce(nullif(trim(handle), ''), 'Um comprador')
  into v_name
  from public.profiles
  where id = p_buyer_id;

  v_name := coalesce(v_name, 'Um comprador');

  select coalesce(nullif(trim(ref_code), ''), ''),
         coalesce(nullif(trim(title), ''), '')
  into v_ref, v_title
  from public.live_items
  where id = p_live_item_id
  limit 1;

  if v_title <> '' then
    v_label := v_title;
  elsif v_ref <> '' then
    v_label := 'Ref ' || v_ref;
  else
    v_label := 'artigo';
  end if;

  v_body := '✅ ' || v_name || ' comprou ' || v_label;

  if exists (
    select 1
    from public.live_messages m
    where m.live_id = p_live_id
      and m.kind = 'system'
      and m.user_id = p_buyer_id
      and m.body = v_body
      and m.created_at > now() - interval '15 minutes'
  ) then
    return true;
  end if;

  insert into public.live_messages (
    live_id,
    user_id,
    kind,
    body,
    sender_label
  ) values (
    p_live_id,
    p_buyer_id,
    'system',
    v_body,
    v_name
  );

  return true;
end;
$function$;


-- 12. ensure_seguro_fleaber_paid_message: caller = buyer OU seller da order (service_role mantido)
CREATE OR REPLACE FUNCTION public.batata_ensure_seguro_fleaber_paid_message(p_order_id uuid, p_buyer_id uuid, p_seller_id uuid, p_product_id uuid, p_chat_id uuid DEFAULT NULL::uuid, p_total_eur numeric DEFAULT NULL::numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_role text := coalesce(auth.role(), '');
  v_uid uuid := auth.uid();
  v_chat_id uuid;
  v_msg_id bigint;
  v_text text;
  v_existing_chat uuid;
  v_existing_msg bigint;
  v_oid text := p_order_id::text;
  v_is_service boolean;
  v_o_buyer uuid;
  v_o_seller uuid;
BEGIN
  IF p_order_id IS NULL OR p_buyer_id IS NULL OR p_seller_id IS NULL OR p_product_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'missing_args');
  END IF;
  -- C1-296: current_user dentro de SECURITY DEFINER é sempre o owner → usar session_user.
  v_is_service := v_role = 'service_role'
    OR coalesce(current_setting('request.jwt.claim.role', true), '') = 'service_role'
    OR (v_uid IS NULL AND session_user IN ('postgres', 'supabase_admin'));
  IF NOT v_is_service THEN
    IF v_uid IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
    END IF;
    SELECT o.buyer_id, o.seller_id INTO v_o_buyer, v_o_seller
    FROM public.orders o WHERE o.id = p_order_id;
    IF NOT FOUND
       OR v_uid NOT IN (v_o_buyer, v_o_seller)
       OR p_buyer_id IS DISTINCT FROM v_o_buyer
       OR p_seller_id IS DISTINCT FROM v_o_seller THEN
      RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
    END IF;
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtextextended('seguro_paid:' || v_oid, 0)
  );

  -- Aceitar JSON com ou sem espaços após ':' (jsonb::text vs encode Dart).
  SELECT cm.id, cm.chat_id
    INTO v_existing_msg, v_existing_chat
  FROM public.chat_messages cm
  WHERE cm.text LIKE '%seguro_fleaber_paid%'
    AND cm.text LIKE ('%' || v_oid || '%')
  ORDER BY cm.created_at ASC, cm.id ASC
  LIMIT 1;

  IF v_existing_chat IS NOT NULL THEN
    DELETE FROM public.chat_messages cm
    WHERE cm.text LIKE '%seguro_fleaber_paid%'
      AND cm.text LIKE ('%' || v_oid || '%')
      AND cm.id IS DISTINCT FROM v_existing_msg;

    UPDATE public.chats
    SET last_message = 'Compra paga pelo Seguro Fleaber',
        last_message_time = timezone('utc', now())
    WHERE id = v_existing_chat;

    RETURN jsonb_build_object(
      'ok', true,
      'chat_id', v_existing_chat,
      'message_id', v_existing_msg,
      'reused', true
    );
  END IF;

  v_chat_id := p_chat_id;
  IF v_chat_id IS NULL THEN
    INSERT INTO public.chats (user_a, user_b, product_id)
    VALUES (p_buyer_id, p_seller_id, p_product_id)
    RETURNING id INTO v_chat_id;
  END IF;

  -- Formato compacto estável (igual ao cliente Dart).
  v_text := 'FLEABER_JSON_V1:{"kind":"seguro_fleaber_paid","order_id":"'
    || v_oid
    || '","total":'
    || CASE WHEN p_total_eur IS NULL THEN 'null' ELSE trim(to_char(p_total_eur, 'FM999999990.099999999')) END
    || ',"v":1}';

  INSERT INTO public.chat_messages (
    sender_id, receiver_id, chat_id, text, is_read, is_reservation
  ) VALUES (
    p_buyer_id, p_seller_id, v_chat_id, v_text, false, true
  ) RETURNING id INTO v_msg_id;

  UPDATE public.chats
  SET last_message = 'Compra paga pelo Seguro Fleaber',
      last_message_time = timezone('utc', now())
  WHERE id = v_chat_id;

  RETURN jsonb_build_object(
    'ok', true,
    'chat_id', v_chat_id,
    'message_id', v_msg_id,
    'reused', false
  );
END;
$function$;


-- 13. validate_delivery fail-closed para métodos desconhecidos
CREATE OR REPLACE FUNCTION public.batata_commerce_validate_delivery(p_shipping_method text, p_delivery jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_sm text := lower(trim(coalesce(p_shipping_method, '')));
  v_d jsonb := coalesce(p_delivery, '{}'::jsonb);
  v_modality text;
  v_is_hand boolean;
  v_is_pickup boolean;
  v_is_home boolean;
  v_ref text;
  v_prov text;
  v_line1 text;
  v_city text;
  v_postal text;
  v_country text;
  v_phone text;
begin
  if octet_length(v_d::text) > 4096 then
    return jsonb_build_object('ok', false, 'error', 'delivery_too_large');
  end if;

  v_modality := lower(trim(coalesce(v_d->>'shipping_modality', v_d->>'modality', '')));
  v_is_hand := public.batata_shipping_method_is_hand(v_sm)
               or v_modality in ('hand', 'mao', 'mão', 'in_hand');
  v_is_pickup := public.batata_shipping_method_is_pickup(v_sm)
                 or v_modality in ('shop_to_shop', 's2s', 'pickup', 'pudo', 'levantamento')
                 or coalesce(v_d->>'delivery_point_ref', v_d->>'point_ref', '') <> '';

  -- Pickup wins over '%dpd%' home heuristics (dpd_pickup must not demand line1).
  v_is_home := (not v_is_hand) and (not v_is_pickup) and (
    v_modality in ('shop_to_home', 's2h', 'home', 'casa', 'morada')
    or v_sm like '%casa%' or v_sm like '%home%' or v_sm like '%morada%'
    or v_sm like '%transport%' or v_sm like '%carrier%'
    or v_sm like '%ctt%' or v_sm like '%envio%'
    or v_sm in ('dpd', 'carrier', 'shop_to_home', 's2h', 'home')
    or (v_sm like '%dpd%' and v_sm not like '%pickup%' and v_sm not like '%pudo%')
  );

  -- C1-296: sem fallback incondicional v_is_home := true — método desconhecido falha fechado
  -- (invalid_shipping_method no fim da função).

  if v_is_hand and not v_is_home and not v_is_pickup then
    return jsonb_build_object('ok', true, 'modality', 'hand');
  end if;

  if v_is_pickup then
    v_ref := trim(coalesce(nullif(v_d->>'delivery_point_ref',''), v_d->>'point_ref', ''));
    v_prov := lower(trim(coalesce(nullif(v_d->>'delivery_point_provider',''), v_d->>'point_provider', 'dpd')));
    if v_ref is null or length(v_ref) < 3 or length(v_ref) > 64 then
      return jsonb_build_object('ok', false, 'error', 'invalid_pickup_ref');
    end if;
    if v_prov not in ('dpd','pickup','pudo','shop_to_shop','s2s','dpd_pickup') then
      return jsonb_build_object('ok', false, 'error', 'invalid_pickup_provider');
    end if;
    if v_ref !~ '^[A-Za-z0-9_.:-]{3,64}$' then
      return jsonb_build_object('ok', false, 'error', 'invalid_pickup_ref');
    end if;
    return jsonb_build_object('ok', true, 'modality', 'pickup');
  end if;

  if v_is_home then
    v_line1 := trim(coalesce(v_d->>'line1', ''));
    v_city := trim(coalesce(v_d->>'city', ''));
    v_postal := trim(coalesce(v_d->>'postal_code', v_d->>'postal', ''));
    v_country := upper(trim(coalesce(v_d->>'country', '')));
    v_phone := trim(coalesce(v_d->>'phone', ''));
    if v_line1 = '' or length(v_line1) > 120 then
      return jsonb_build_object('ok', false, 'error', 'invalid_line1');
    end if;
    if v_city = '' or length(v_city) > 80 then
      return jsonb_build_object('ok', false, 'error', 'invalid_city');
    end if;
    if v_country not in (
      'PT','ES','FR','DE','IT','BE','NL','LU','AT','IE','GB','CH',
      'PL','CZ','SK','HU','RO','BG','HR','SI','GR','SE','DK','FI','NO','EE','LV','LT','MT','CY','IS','LI'
    ) then
      return jsonb_build_object('ok', false, 'error', 'invalid_country');
    end if;
    if v_country = 'PT' and v_postal !~ '^[0-9]{4}-[0-9]{3}$' then
      return jsonb_build_object('ok', false, 'error', 'invalid_postal_code');
    end if;
    if v_country is distinct from 'PT' and (v_postal = '' or length(v_postal) > 16) then
      return jsonb_build_object('ok', false, 'error', 'invalid_postal_code');
    end if;
    if v_phone = '' or length(v_phone) > 20 or v_phone !~ '^\+?[0-9][0-9 \-]{5,18}$' then
      return jsonb_build_object('ok', false, 'error', 'invalid_phone');
    end if;
    return jsonb_build_object('ok', true, 'modality', 'home');
  end if;

  if v_sm = '' then
    return jsonb_build_object('ok', false, 'error', 'missing_shipping_method');
  end if;
  -- Ambiguous aliases (free/gratis/…) — fail closed (F-A4-2932-003)
  return jsonb_build_object('ok', false, 'error', 'invalid_shipping_method');
end;
$function$;


-- 14. product_offers guard_write: freeze expires_at / chat_id / list_price (JWT)
CREATE OR REPLACE FUNCTION public.batata_product_offers_guard_write()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_new_st text;
  v_old_st text;
begin
  if v_role is distinct from 'authenticated' or v_uid is null then
    return NEW;
  end if;

  if TG_OP = 'UPDATE' then
    -- C1-296: JWT nunca altera prazo / chat / preço de lista
    NEW.expires_at := OLD.expires_at;
    NEW.chat_id := OLD.chat_id;
    NEW.list_price := OLD.list_price;
    v_new_st := lower(trim(coalesce(NEW.status, '')));
    v_old_st := lower(trim(coalesce(OLD.status, '')));

    if v_new_st = 'accepted' and v_old_st is distinct from 'accepted' then
      if OLD.expires_at is not null and OLD.expires_at <= now() then
        raise exception 'offer_expired' using errcode = '23514';
      end if;
      if NEW.expires_at is not null and NEW.expires_at <= now() then
        raise exception 'offer_expired' using errcode = '23514';
      end if;
    end if;

    -- Após accept: amount + expires_at imutáveis via JWT
    if v_old_st in ('accepted', 'awaiting_payment', 'paid', 'pago', 'purchased') then
      NEW.amount := OLD.amount;
      NEW.expires_at := OLD.expires_at;
      NEW.product_id := OLD.product_id;
      NEW.buyer_id := OLD.buyer_id;
      NEW.seller_id := OLD.seller_id;
      NEW.list_price := OLD.list_price;
    end if;
  end if;

  return NEW;
end;
$function$;


-- =============================================================================
-- 15. Purge de sessões guest expiradas (revoga; não apaga — FKs attempts/orders)
-- =============================================================================
create or replace function public.batata_commerce_guest_sessions_purge_expired(
  p_limit int default 1000
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_n int := 0;
  v_lim int := greatest(1, least(coalesce(p_limit, 1000), 10000));
begin
  if coalesce(auth.role(), '') is distinct from 'service_role'
     and not (auth.uid() is null and session_user in ('postgres', 'supabase_admin')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;

  with victims as (
    select g.id
    from public.commerce_guest_sessions g
    where g.revoked_at is null
      and g.expires_at < timezone('utc', now())
    order by g.expires_at
    limit v_lim
  )
  update public.commerce_guest_sessions g
     set revoked_at = timezone('utc', now())
  from victims v
  where g.id = v.id;

  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', true, 'revoked', v_n);
end;
$$;

revoke all on function public.batata_commerce_guest_sessions_purge_expired(int)
  from public, anon, authenticated;
grant execute on function public.batata_commerce_guest_sessions_purge_expired(int)
  to service_role;

-- =============================================================================
-- 16. storage seller-trade-docs INSERT — exige perfil profissional (is_trader)
--     (UI só mostra upload com is_trader=true; select/delete own inalterados)
-- =============================================================================
do $$
begin
  if to_regclass('public.seller_trade_profiles') is not null then
    drop policy if exists seller_trade_docs_insert_own on storage.objects;
    create policy seller_trade_docs_insert_own on storage.objects
      for insert to authenticated
      with check (
        bucket_id = 'seller-trade-docs'
        and (storage.foldername(name))[1] = (auth.uid())::text
        and exists (
          select 1 from public.seller_trade_profiles tp
          where tp.user_id = auth.uid() and tp.is_trader = true
        )
      );
  else
    raise notice 'seller_trade_profiles missing — policy unchanged';
  end if;
end $$;

-- =============================================================================
-- Higiene: holds activos cuja tentativa já foi paga → consumed (idempotente)
-- =============================================================================
update public.commerce_checkout_holds h
   set status = 'consumed',
       consumed_at = coalesce(h.consumed_at, timezone('utc', now()))
 where h.status = 'active'
   and (
     exists (
       select 1 from public.commerce_checkout_attempts a
       where a.id = h.attempt_id and a.status = 'payment_succeeded'
     )
     or exists (
       select 1 from public.orders o
       where o.checkout_attempt_id = h.attempt_id
         and o.product_id is not distinct from h.product_id
         and lower(trim(coalesce(o.status, ''))) in ('pago', 'enviado', 'entregue', 'concluido', 'recebido')
     )
   );

notify pgrst, 'reload schema';

commit;
