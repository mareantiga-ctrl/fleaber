-- residual GUC authenticated/service order updaters
CREATE OR REPLACE FUNCTION public.batata_admin_ops_env_bind_order(p_order_id uuid, p_session_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_sess public.ops_env_sessions%rowtype;
  v_ord public.orders%rowtype;
begin
  if v_uid is null or not public.batata_is_platform_admin(v_uid) then
    raise exception 'not_admin';
  end if;

  select * into v_ord from public.orders where id = p_order_id for update;
  if not found then
    raise exception 'order_not_found';
  end if;
  if public.batata_order_ops_env_locked(v_ord) then
    raise exception 'order_already_in_payment_or_shipping_cycle';
  end if;

  if p_session_id is null then
    select * into v_sess from public.ops_env_sessions
    where is_active order by created_at desc limit 1;
  else
    select * into v_sess from public.ops_env_sessions where id = p_session_id;
  end if;
  if not found then
    raise exception 'session_not_found';
  end if;

  perform set_config('batata.allow_internal_order_cols', '1', true);
  update public.orders
  set ops_stripe_mode = v_sess.stripe_mode,
      ops_dpd_mode = v_sess.dpd_mode,
      ops_env_session_id = v_sess.id
  where id = p_order_id;

  insert into public.ops_env_audit (
    actor_id, action, stripe_mode, dpd_mode, order_id, session_id, detail
  ) values (
    v_uid, 'order_bind', v_sess.stripe_mode, v_sess.dpd_mode, p_order_id, v_sess.id,
    jsonb_build_object('prev_stripe', v_ord.ops_stripe_mode, 'prev_dpd', v_ord.ops_dpd_mode)
  );

  return jsonb_build_object(
    'ok', true,
    'order_id', p_order_id,
    'stripe_mode', v_sess.stripe_mode,
    'dpd_mode', v_sess.dpd_mode,
    'execution_ready', (v_sess.stripe_mode = 'test' and v_sess.dpd_mode = 'qa')
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.batata_admin_resolve_dispute(p_dispute_id uuid, p_resolution text, p_note text DEFAULT ''::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_dispute public.order_disputes%rowtype;
  v_order public.orders%rowtype;
  v_note text := coalesce(nullif(trim(p_note), ''), 'Decisão da Administração Fleaber');
begin
  if not public.batata_is_admin() then
    raise exception 'Apenas administradores podem resolver disputas.';
  end if;

  select * into v_dispute
  from public.order_disputes
  where id = p_dispute_id;

  if not found then
    return false;
  end if;

  select * into v_order
  from public.orders
  where id = v_dispute.order_id;

  if not found then
    return false;
  end if;

  insert into public.order_dispute_replies (
    dispute_id,
    sender_id,
    message,
    proof_photos
  ) values (
    v_dispute.id,
    auth.uid(),
    v_note,
    '{}'
  );

  if p_resolution = 'favor_buyer_refund' then
    perform public.batata_refund_buyer_wallet_for_order(v_order.id);

  perform set_config('batata.allow_internal_order_cols', '1', true);
    update public.orders
    set status = 'devolvida',
        returned_at = coalesce(returned_at, now())
    where id = v_order.id;

    update public.order_disputes
    set status = 'resolvida',
        current_turn = 'administracao',
        admin_resolution = 'favor_buyer_refund',
        admin_resolution_note = v_note,
        next_deadline = now()
    where id = v_dispute.id;

    return true;
  end if;

  if p_resolution = 'favor_seller' then
    update public.orders
    set status = 'concluido'
    where id = v_order.id;

    perform public.batata_release_seller_wallet_for_order(v_order.id);

    update public.order_disputes
    set status = 'resolvida',
        current_turn = 'administracao',
        admin_resolution = 'favor_seller',
        admin_resolution_note = v_note,
        next_deadline = now()
    where id = v_dispute.id;

    return true;
  end if;

  if p_resolution = 'approve_return' then
    update public.orders
    set status = 'em_devolucao'
    where id = v_order.id;

    update public.order_disputes
    set buyer_decision = 'accepted_return',
        status = 'respondida_comprador',
        current_turn = 'comprador',
        return_label_created_at = coalesce(return_label_created_at, now()),
        return_label_deadline = now() + interval '5 days',
        return_label_url = coalesce(
          return_label_url,
          'https://fleaber.app/return-label/' || v_order.id::text
        ),
        admin_resolution = 'approve_return',
        admin_resolution_note = v_note,
        next_deadline = now() + interval '5 days'
    where id = v_dispute.id;

    return true;
  end if;

  return false;
end;
$function$;

CREATE OR REPLACE FUNCTION public.batata_release_seller_wallet_for_order(p_order_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_order public.orders%rowtype;
  v_product_title text;
  v_amount numeric;
  v_base numeric;
  v_remaining numeric;
  v_done boolean;
  v_cleared int;
  v_ship text;
  v_risk text;
begin
  perform set_config('batata.wallet_internal', '1', true);
  perform pg_advisory_xact_lock(
    ('x' || substr(md5(p_order_id::text), 1, 16))::bit(64)::bigint
  );

  select * into v_order from public.orders where id = p_order_id for update;
  if not found or v_order.seller_id is null then
    return false;
  end if;

  if auth.uid() is not null and auth.uid() <> v_order.buyer_id
     and coalesce(auth.role(), '') = 'authenticated'
     and not public.batata_is_admin() then
    return false;
  end if;

  if lower(coalesce(v_order.status, '')) not in ('concluido') then
    return false;
  end if;

  if v_order.funds_hold_until is not null
     and v_order.funds_hold_until > now() then
    return false;
  end if;

  if coalesce(nullif(trim(v_order.stripe_dispute_status), ''), '') <> ''
     and lower(v_order.stripe_dispute_status) not in (
       'won', 'lost', 'warning_closed', 'charge_refunded'
     ) then
    if lower(v_order.stripe_dispute_status) in (
      'needs_response', 'under_review', 'warning_needs_response',
      'warning_under_review'
    ) then
      return false;
    end if;
  end if;

  if coalesce(v_order.consumer_withdrawal_status, '') in (
    'requested', 'return_in_transit', 'open'
  ) then
    return false;
  end if;

  select risk_status into v_risk from public.wallets where id = v_order.seller_id;
  if coalesce(v_risk, 'clear') in ('risk_hold', 'under_review', 'permanent_ban') then
    return false;
  end if;

  v_ship := coalesce(v_order.shipping_method, '');
  if v_order.shipped_at is null
     and not public.batata_shipping_method_is_hand(v_ship) then
    return false;
  end if;

  if v_order.wallet_release_processed_at is not null then
    return false;
  end if;

  if v_order.wallet_refund_processed_at is not null then
  perform set_config('batata.allow_internal_order_cols', '1', true);
    update public.orders
    set wallet_release_processed_at = now()
    where id = v_order.id and wallet_release_processed_at is null;
    return false;
  end if;

  if exists (
    select 1 from public.order_disputes d
    where d.order_id = v_order.id
      and lower(coalesce(d.status, '')) is distinct from 'recusada'
      and lower(coalesce(d.status, '')) is distinct from 'fechada'
      and lower(coalesce(d.status, '')) is distinct from 'resolvida'
  ) then
    return false;
  end if;

  if coalesce(nullif(trim(v_order.stripe_refund_id), ''), '') <> '' then
    update public.orders
    set wallet_release_processed_at = now(),
        wallet_refund_processed_at = coalesce(wallet_refund_processed_at, now())
    where id = v_order.id and wallet_release_processed_at is null;
    return false;
  end if;

  if exists (
    select 1 from public.stripe_checkout_events e
    where e.order_id = v_order.id
      and lower(coalesce(e.event, '')) in ('refund_created', 'charge.refunded')
  ) then
    update public.orders
    set wallet_release_processed_at = now(),
        wallet_refund_processed_at = coalesce(wallet_refund_processed_at, now())
    where id = v_order.id and wallet_release_processed_at is null;
    return false;
  end if;

  v_base := public.batata_order_wallet_base_eur(v_order);
  v_remaining := public.batata_order_wallet_remaining_eur(v_order);

  if v_base <= 0 or v_remaining <= 0 then
    update public.orders
    set wallet_release_processed_at = now()
    where id = v_order.id and wallet_release_processed_at is null;
    get diagnostics v_cleared = row_count;
    return v_cleared > 0 and v_base <= 0;
  end if;

  select nullif(trim(title), '') into v_product_title
  from public.products where id = v_order.product_id;

  v_amount := least(
    greatest(v_base - public.batata_order_commission_amount(v_base), 0),
    v_remaining
  );

  if v_amount <= 0 then
    update public.orders
    set wallet_release_processed_at = now()
    where id = v_order.id and wallet_release_processed_at is null;
    return true;
  end if;

  v_done := public.batata_credit_wallet_once(
    v_order.seller_id, v_order.id, v_amount, 'venda',
    'Venda de ' || coalesce(v_product_title, 'artigo Fleaber')
  );

  if v_done then
    perform public.batata_record_fleaber_commission_once(
      v_order.id, public.batata_order_commission_amount(v_base),
      'protection_fee', 'Taxa de Proteção Fleaber'
    );
    update public.orders set wallet_release_processed_at = now() where id = v_order.id;
    -- ZIP 166: notificação in-app (sem email comercial novo)
    perform public.batata_notify_wallet_funds_released(
      v_order.seller_id, v_order.id, v_amount
    );
  end if;
  return v_done;
end;
$function$;

CREATE OR REPLACE FUNCTION public.batata_restore_product_stock_on_cancelled_order()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_units int;
  v_before int;
  v_after int;
  v_old text;
  v_new text;
  v_pm text;
  v_cleared int;
  v_restore boolean := false;
  v_captured boolean := false;
  v_refunded boolean := false;
begin
  v_old := lower(trim(coalesce(old.status, '')));
  v_new := lower(trim(coalesce(new.status, '')));

  if new.product_id is null then
    return new;
  end if;

  if v_new is not distinct from v_old then
    return new;
  end if;

  if v_new in (
    'cancelado', 'cancelada', 'cancelled', 'canceled', 'anulado', 'anulada'
  ) or position('cancelad' in v_new) > 0
    or position('anulad' in v_new) > 0 then
    v_restore := true;
  end if;

  if v_new = 'devolvida' then
    v_captured :=
      coalesce(new.amount_paid_cents, 0) > 0
      or coalesce(nullif(trim(coalesce(new.stripe_payment_intent_id, '')), ''), '') <> '';
    v_refunded :=
      coalesce(nullif(trim(coalesce(new.stripe_refund_id, '')), ''), '') <> '';
    -- Só restaura stock se não há captura viva (off-platform) OU já houve refund
    if not v_captured or v_refunded then
      v_restore := true;
    else
      -- captura viva sem refund: não libertar stock (anti oversell AM3)
      return new;
    end if;
  end if;

  if not v_restore then
    return new;
  end if;

  v_pm := lower(trim(coalesce(new.payment_method, '')));
  if v_pm like '%rifa%'
     or v_pm like '%prémio%'
     or v_pm like '%premio%' then
  perform set_config('batata.allow_internal_order_cols', '1', true);
    update public.orders
       set stock_units_applied = null
     where id = new.id
       and stock_units_applied is not null;
    return new;
  end if;

  v_units := new.stock_units_applied;
  if v_units is null or v_units <= 0 then
    return new;
  end if;

  update public.orders
     set stock_units_applied = null
   where id = new.id
     and stock_units_applied is not null;
  get diagnostics v_cleared = row_count;
  if v_cleared = 0 then
    return new;
  end if;

  select quantity into v_before
  from public.products
  where id = new.product_id;

  update public.products
     set quantity = coalesce(quantity, 0) + v_units,
         is_sold = false,
         list_on_marketplace = true
   where id = new.product_id
   returning quantity into v_after;

  raise log
    'BATATA_STOCK restore order=% product=% units=% qty_before=% qty_after=% old_status=% new_status=%',
    new.id, new.product_id, v_units, v_before, v_after, v_old, v_new;

  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.batata_ref_history_close(p_seller_id uuid, p_history_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_item_ids uuid[];
  v_preview jsonb;
  v_cancelled int := 0;
  v_rows int := 0;
begin
  if p_seller_id is null or p_history_id is null then
    return jsonb_build_object('ok', false, 'error', 'params_required');
  end if;

  if auth.uid() is distinct from p_seller_id
     and not public.batata_staff_has_permission(p_seller_id, 'can_manage_reservations') then
    return jsonb_build_object('ok', false, 'error', 'not_allowed');
  end if;

  v_preview := public.batata_ref_history_close_preview(p_seller_id, p_history_id);
  if coalesce(v_preview->>'ok', 'false') <> 'true' then
    return v_preview;
  end if;

  v_item_ids := public.batata_ref_history_item_ids(p_history_id);

  update public.live_reservation_requests
  set
    status = 'rejected',
    notes = trim(both ' |' from coalesce(notes, '') || ' | history_closed'),
    updated_at = now()
  where live_item_id = any (v_item_ids)
    and seller_id = p_seller_id
    and status in ('pending', 'accepted');

  get diagnostics v_cancelled = row_count;

  perform set_config('batata.allow_internal_order_cols', '1', true);
  update public.orders
  set status = 'cancelado'
  where live_item_id = any (v_item_ids)
    and seller_id = p_seller_id
    and lower(trim(coalesce(status, ''))) in (
      'reserva_pendente', 'reservado', 'aguarda_confirmacao', 'pendente'
    )
    and lower(trim(coalesce(status, ''))) not in (
      'cancelado', 'cancelada', 'cancelled', 'canceled', 'anulado', 'anulada'
    );

  get diagnostics v_rows = row_count;
  v_cancelled := v_cancelled + v_rows;

  insert into public.ref_histories (
    id, seller_id, ref_code_normalized, ref_code_display,
    display_title, display_photo_url, status, closed_at, closed_by, updated_at
  )
  select
    p_history_id,
    p_seller_id,
    coalesce(
      nullif(public.batata_normalize_ref(coalesce(rh.ref_code_display, li.ref_code)), ''),
      'ref'
    ),
    coalesce(rh.ref_code_display, li.ref_code, 'ref'),
    coalesce(rh.display_title, li.title),
    coalesce(rh.display_photo_url, li.photo_url),
    'closed',
    now(),
    auth.uid(),
    now()
  from (select 1) x
  left join public.ref_histories rh on rh.id = p_history_id
  left join lateral (
    select li2.ref_code, li2.title, li2.photo_url
    from public.live_items li2
    where coalesce(li2.logical_item_id, li2.id) = p_history_id
    order by li2.updated_at desc
    limit 1
  ) li on true
  on conflict (id) do update
  set
    status = 'closed',
    closed_at = now(),
    closed_by = auth.uid(),
    updated_at = now();

  perform public.batata_ref_history_audit(
    p_history_id, p_seller_id, 'history_closed', p_reason,
    jsonb_build_object(
      'cancelled_total', v_cancelled,
      'preview', v_preview
    )
  );

  return jsonb_build_object(
    'ok', true,
    'history_id', p_history_id,
    'cancelled_total', v_cancelled
  );
end;
$function$;

