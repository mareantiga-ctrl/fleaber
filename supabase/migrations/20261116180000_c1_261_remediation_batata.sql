-- Mission 261 — C1 consolidated remediation (D20/D21 Priority A)
-- PROD-safe: no financial history rewrite; no flag activation; no DPD create ON.

-- ---------------------------------------------------------------------------
-- D21-F001: seal shipping once per checkout attempt (not per line)
-- Primary line (oldest order id) gets attempt.shipping_cents; siblings get 0.
-- Weights/modality still sealed on every line. Σ shipping_cents_charged = attempt.
-- ---------------------------------------------------------------------------
create or replace function public.batata_commerce_seal_attempt_orders_shipping(p_attempt_id uuid)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_att record;
  v_ship int;
  v_total_kg numeric;
  v_band text;
  v_mod text;
  v_lines jsonb := '[]'::jsonb;
  v_agg jsonb;
  v_method text;
  v_provider text;
  v_point text;
  r record;
  v_line jsonb;
  v_line_kg numeric;
  v_line_band text;
  v_primary uuid;
begin
  select * into v_att from public.commerce_checkout_attempts where id = p_attempt_id;
  if not found then
    return;
  end if;

  v_ship := coalesce(v_att.shipping_cents, 0);
  v_method := lower(trim(coalesce(v_att.shipping_method, '')));
  v_provider := lower(trim(coalesce(v_att.delivery_point_provider, '')));
  v_point := nullif(trim(coalesce(v_att.delivery_point_ref, '')), '');

  if public.batata_shipping_method_is_hand(v_method) then
    v_mod := 'hand';
  elsif public.batata_shipping_method_is_pickup(v_method)
        or v_provider in ('dpd_pickup', 'pickup', 'pudo')
        or v_point is not null then
    v_mod := 'shop_to_shop';
    if v_point is null then
      raise exception 'pickup_point_required' using errcode = '22023';
    end if;
  else
    v_mod := 'shop_to_home';
  end if;

  if v_mod = 'hand' then
    perform set_config('batata.allow_internal_order_cols', '1', true);
    update public.orders o
    set shipping_cents_charged = 0,
        shipping_modality = 'hand',
        dpd_service = 'hand',
        shipping_method = case
          when public.batata_shipping_method_is_hand(o.shipping_method) then o.shipping_method
          else 'hand'
        end,
        delivery_point_ref = null,
        delivery_point_provider = null,
        delivery_point_label = null
    where o.checkout_attempt_id = p_attempt_id;
    return;
  end if;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'product_id', o.product_id,
      'quantity', greatest(1, coalesce(o.quantity, 1)),
      'order_id', o.id
    )
  ), '[]'::jsonb)
    into v_lines
  from public.orders o
  where o.checkout_attempt_id = p_attempt_id
    and o.product_id is not null;

  v_agg := public.batata_commerce_aggregate_lines_weight(v_lines);
  if coalesce((v_agg->>'ok')::boolean, false) is not true then
    raise exception '%', coalesce(v_agg->>'message', v_agg->>'error', 'weight_required')
      using errcode = '22023';
  end if;

  v_total_kg := (v_agg->>'total_kg')::numeric;
  v_band := v_agg->>'band';

  select o.id into v_primary
  from public.orders o
  where o.checkout_attempt_id = p_attempt_id
  order by o.created_at nulls last, o.id
  limit 1;

  for r in
    select o.id as order_id, o.product_id, greatest(1, coalesce(o.quantity, 1)) as qty
    from public.orders o
    where o.checkout_attempt_id = p_attempt_id
    order by o.created_at nulls last, o.id
  loop
    v_line := null;
    select e
      into v_line
    from jsonb_array_elements(coalesce(v_agg->'lines', '[]'::jsonb)) e
    where (e->>'product_id')::uuid = r.product_id
    limit 1;

    v_line_kg := coalesce((v_line->>'line_kg')::numeric, null);
    if v_line_kg is null then
      raise exception 'weight_required' using errcode = '22023';
    end if;
    v_line_band := coalesce(v_line->>'band', public.batata_dpd_weight_band(v_line_kg));

    perform set_config('batata.allow_internal_order_cols', '1', true);
    update public.orders o
    set
      shipping_cents_charged = case
        when o.id = v_primary then v_ship
        else 0
      end,
      shipping_weight_kg = v_line_kg,
      shipping_weight_band = v_line_band,
      shipping_weight_charged_kg = v_total_kg,
      shipping_weight_charged_band = v_band,
      shipping_modality = v_mod,
      dpd_service = v_mod,
      shipping_method = case
        when v_mod = 'shop_to_shop' then 'dpd_pickup'
        else coalesce(nullif(trim(o.shipping_method), ''), 'carrier')
      end,
      delivery_point_ref = case
        when v_mod = 'shop_to_shop' then coalesce(o.delivery_point_ref, v_att.delivery_point_ref)
        else null
      end
    where o.id = r.order_id;
  end loop;
end;
$function$;

revoke all on function public.batata_commerce_seal_attempt_orders_shipping(uuid)
  from public, anon, authenticated;
grant execute on function public.batata_commerce_seal_attempt_orders_shipping(uuid)
  to service_role;

comment on function public.batata_commerce_seal_attempt_orders_shipping(uuid) is
  '261/D21-F001: shipping_cents_charged sealed once (primary order); siblings 0.';

-- ---------------------------------------------------------------------------
-- D20-F003: party-gate refund eligibility oracle
-- ---------------------------------------------------------------------------
create or replace function public.batata_order_allows_seller_stripe_refund(p_order_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_st text;
  v_shipped timestamptz;
  v_open_dispute boolean;
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_buyer uuid;
  v_seller uuid;
begin
  if p_order_id is null then
    return jsonb_build_object('ok', false, 'error', 'missing_order');
  end if;

  select lower(trim(coalesce(o.status, ''))), o.shipped_at, o.buyer_id, o.seller_id
    into v_st, v_shipped, v_buyer, v_seller
  from public.orders o
  where o.id = p_order_id;

  if v_st is null then
    return jsonb_build_object('ok', false, 'error', 'order_not_found');
  end if;

  -- service_role / engine may call without JWT party context
  if v_role is distinct from 'service_role' then
    if v_uid is null then
      return jsonb_build_object('ok', false, 'error', 'not_authenticated');
    end if;
    if v_uid is distinct from v_buyer and v_uid is distinct from v_seller then
      return jsonb_build_object('ok', false, 'error', 'forbidden');
    end if;
  end if;

  if v_st in ('cancelado', 'cancelled', 'canceled', 'devolvida') then
    return jsonb_build_object('ok', true, 'status', v_st, 'terminal', true);
  end if;

  if v_shipped is not null then
    return jsonb_build_object(
      'ok', false,
      'error', 'order_refund_blocked_shipped',
      'status', v_st
    );
  end if;

  if v_st in (
    'enviado',
    'concluido',
    'concluído',
    'entregue',
    'pedido_devolucao',
    'em_devolucao',
    'devolucao_entregue',
    'disputa_devolucao_vendedor'
  ) then
    return jsonb_build_object(
      'ok', false,
      'error', 'order_refund_blocked_status',
      'status', v_st
    );
  end if;

  select exists (
    select 1
    from public.order_disputes d
    where d.order_id = p_order_id
      and lower(trim(coalesce(d.status, ''))) in (
        'aberta', 'open', 'pending', 'em_analise', 'em_análise'
      )
  ) into v_open_dispute;

  if coalesce(v_open_dispute, false) then
    return jsonb_build_object(
      'ok', false,
      'error', 'order_refund_blocked_open_dispute',
      'status', v_st
    );
  end if;

  return jsonb_build_object('ok', true, 'status', v_st);
end;
$$;

-- ---------------------------------------------------------------------------
-- D20-F004: revoke anon cooldown oracle (engine/authenticated only)
-- ---------------------------------------------------------------------------
revoke all on function public.batata_buyer_cancel_cooldown_active(uuid, uuid, interval)
  from public, anon;
grant execute on function public.batata_buyer_cancel_cooldown_active(uuid, uuid, interval)
  to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- D20-F005: profiles INSERT must match auth.uid()
-- ---------------------------------------------------------------------------
do $$
declare
  r record;
begin
  for r in
    select policyname
    from pg_policies
    where schemaname = 'public'
      and tablename = 'profiles'
      and cmd = 'INSERT'
  loop
    execute format('drop policy if exists %I on public.profiles', r.policyname);
  end loop;
end $$;

create policy profiles_insert_own
  on public.profiles
  for insert
  to authenticated
  with check (id = auth.uid());

-- service_role bypasses RLS; keep authenticated self-insert only.

-- ---------------------------------------------------------------------------
-- D21-F009: pago guard — also reject amount_paid_cents <= 0
-- Preserves GUC batata.allow_pago_null_amount for classified heal.
-- ---------------------------------------------------------------------------
create or replace function public.batata_orders_guard_pago_amount_paid()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if TG_OP is distinct from 'UPDATE' and TG_OP is distinct from 'INSERT' then
    return NEW;
  end if;

  if lower(trim(coalesce(NEW.status, ''))) = 'pago'
     and (NEW.amount_paid_cents is null or NEW.amount_paid_cents <= 0)
  then
    if coalesce(current_setting('batata.allow_pago_null_amount', true), '') = '1' then
      return NEW;
    end if;
    raise exception 'pago_requires_positive_amount_paid_cents'
      using errcode = 'check_violation',
            hint = 'Set amount_paid_cents > 0 before status=pago, or batata.allow_pago_null_amount=1 for classified heal';
  end if;
  return NEW;
end;
$function$;

-- ---------------------------------------------------------------------------
-- D21-F006: backfill released_at where status=released and null (audit only)
-- ---------------------------------------------------------------------------
update public.commerce_checkout_holds
set released_at = coalesce(created_at, timezone('utc', now()))
where lower(trim(coalesce(status, ''))) = 'released'
  and released_at is null;

-- ---------------------------------------------------------------------------
-- Cron await: bump pg_net wait helper if exists (observability; non-destructive)
-- ---------------------------------------------------------------------------
do $$
begin
  if exists (
    select 1 from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = 'batata_pgnet_await_status'
  ) then
    execute $q$
      create or replace function public.batata_pgnet_await_status(
        p_request_id bigint,
        p_timeout_ms int default 25000
      )
      returns jsonb
      language plpgsql
      security definer
      set search_path = public, net
      as $f$
      declare
        v_deadline timestamptz := clock_timestamp() + make_interval(secs => greatest(1, p_timeout_ms) / 1000.0);
        v_row record;
      begin
        loop
          select id, status_code, content::text as body, error_msg
            into v_row
          from net._http_response
          where id = p_request_id;
          if found and v_row.status_code is not null then
            return jsonb_build_object(
              'ok', true,
              'status_code', v_row.status_code,
              'body', left(coalesce(v_row.body, ''), 2000),
              'error_msg', v_row.error_msg
            );
          end if;
          if clock_timestamp() >= v_deadline then
            return jsonb_build_object(
              'ok', false,
              'alert', 'edge_http_await_timeout',
              'request_id', p_request_id
            );
          end if;
          perform pg_sleep(0.25);
        end loop;
      end;
      $f$;
    $q$;
  end if;
exception when others then
  raise notice 'batata_pgnet_await_status bump skipped: %', sqlerrm;
end $$;
