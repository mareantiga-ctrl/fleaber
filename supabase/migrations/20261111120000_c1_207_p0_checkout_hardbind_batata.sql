-- ZIP 207 — P0 hotfix C7-F-023 + C7-F-019/F-001
-- 1) begin: remover p_seller_id fantasma; férias via seller das linhas; allow_internal no begin
-- 2) money_cols: JWT não grava/rebind checkout_attempt_id (só engine com GUC)

-- Nota: o replace completo de batata_commerce_checkout_begin é aplicado por
-- tool/reports/207-hotfix-p0/apply_hotfix_207.py (preserva corpo PROD actual).
-- Esta migration documenta o contrato dos guards.

create or replace function public.batata_orders_guard_money_cols()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_old_st text;
  v_paid boolean;
  v_internal boolean := false;
  v_allow_ttl boolean := false;
  v_bundle_buyer uuid;
  v_bundle_st text;
begin
  v_internal :=
    coalesce(current_setting('batata.allow_internal_order_cols', true), '') = '1'
    or coalesce(current_setting('batata.wallet_internal', true), '') = '1'
    or coalesce(current_setting('batata.commerce_confirm', true), '') = '1'
    or coalesce(current_setting('batata.commerce_engine', true), '') = '1';

  if v_uid is null or v_role is distinct from 'authenticated' then
    return NEW;
  end if;

  if TG_OP = 'INSERT' then
    if lower(trim(coalesce(NEW.status, ''))) in (
      'pago', 'enviado', 'entregue', 'concluido', 'devolvida'
    ) then
      NEW.status := 'reserva_pendente';
    end if;
    NEW.stripe_checkout_session_id := null;
    NEW.stripe_payment_intent_id := null;
    NEW.stripe_refund_id := null;
    NEW.amount_paid_cents := null;
    NEW.wallet_release_processed_at := null;
    NEW.auto_feedback_processed_at := null;
    -- C7-F-019: buyer JWT não associa attempt no INSERT REST
    if not v_internal then
      NEW.checkout_attempt_id := null;
    end if;
    if NEW.reservation_expires_at is not null then
      NEW.reservation_expires_at := now() + interval '5 days';
    end if;
  end if;

  if NEW.bundle_id is not null
     and (TG_OP = 'INSERT' or NEW.bundle_id is distinct from OLD.bundle_id) then
    select lower(trim(coalesce(b.status, ''))), b.buyer_id
      into v_bundle_st, v_bundle_buyer
    from public.product_bundles b
    where b.id = NEW.bundle_id;
    if not found then
      raise exception 'order_bundle_not_found' using errcode = '23514';
    end if;
    if v_bundle_buyer is distinct from NEW.buyer_id then
      raise exception 'order_bundle_buyer_mismatch' using errcode = '42501';
    end if;
    if v_bundle_st = 'accepted' and coalesce(NEW.quantity, 1) > 1 then
      raise exception 'bundle_order_quantity_must_be_one' using errcode = '23514';
    end if;
  end if;

  if TG_OP = 'INSERT' then
    return NEW;
  end if;

  -- C7-F-019 / F-001: rebind attempt↔order proibido a JWT
  if NEW.checkout_attempt_id is distinct from OLD.checkout_attempt_id then
    if not v_internal then
      raise exception 'order_checkout_attempt_immutable' using errcode = '42501';
    end if;
  end if;

  if NEW.buyer_id is distinct from OLD.buyer_id
     or NEW.seller_id is distinct from OLD.seller_id
     or NEW.product_id is distinct from OLD.product_id
     or NEW.stripe_checkout_session_id is distinct from OLD.stripe_checkout_session_id
     or NEW.stripe_payment_intent_id is distinct from OLD.stripe_payment_intent_id
     or NEW.stripe_refund_id is distinct from OLD.stripe_refund_id
     or NEW.amount_paid_cents is distinct from OLD.amount_paid_cents
     or NEW.price_total is distinct from OLD.price_total
     or NEW.contract_unit_cents is distinct from OLD.contract_unit_cents
     or NEW.contract_qty is distinct from OLD.contract_qty
     or NEW.quantity is distinct from OLD.quantity
     or NEW.payment_method is distinct from OLD.payment_method
  then
    raise exception 'order_money_fields_immutable' using errcode = '42501';
  end if;

  if not v_internal then
    if NEW.wallet_release_processed_at is distinct from OLD.wallet_release_processed_at then
      raise exception 'order_wallet_release_flag_immutable' using errcode = '42501';
    end if;
    if NEW.auto_feedback_processed_at is distinct from OLD.auto_feedback_processed_at then
      raise exception 'order_auto_feedback_flag_immutable' using errcode = '42501';
    end if;
    if NEW.wallet_refund_processed_at is distinct from OLD.wallet_refund_processed_at then
      NEW.wallet_refund_processed_at := OLD.wallet_refund_processed_at;
    end if;
    if NEW.stock_units_applied is distinct from OLD.stock_units_applied then
      NEW.stock_units_applied := OLD.stock_units_applied;
    end if;
  end if;

  if NEW.returned_at is distinct from OLD.returned_at then
    NEW.returned_at := OLD.returned_at;
  end if;

  if NEW.reservation_expires_at is distinct from OLD.reservation_expires_at then
    if NEW.reservation_expires_at is not null
       and NEW.reservation_expires_at > now() + interval '5 days' + interval '1 hour' then
      NEW.reservation_expires_at := now() + interval '5 days';
    end if;

    if OLD.reservation_expires_at is not null
       and OLD.reservation_expires_at < now() then
      NEW.reservation_expires_at := OLD.reservation_expires_at;
    elsif OLD.reservation_expires_at is not null then
      v_allow_ttl :=
        (
          lower(trim(coalesce(OLD.status, ''))) = 'reserva_pendente'
          and lower(trim(coalesce(NEW.status, ''))) = 'reservado'
        )
        or (NEW.product_offer_id is distinct from OLD.product_offer_id);
      if not v_allow_ttl then
        NEW.reservation_expires_at := OLD.reservation_expires_at;
      end if;
    end if;
  end if;

  v_old_st := lower(trim(coalesce(OLD.status, '')));
  v_paid := v_old_st in (
    'pago', 'enviado', 'entregue', 'concluido', 'premio_rifa',
    'pedido_devolucao', 'em_devolucao', 'devolucao_entregue',
    'disputa_devolucao_vendedor', 'devolvida'
  ) or coalesce(OLD.amount_paid_cents, 0) > 0
    or coalesce(OLD.stripe_payment_intent_id, '') <> '';

  if v_paid and NEW.bundle_id is distinct from OLD.bundle_id then
    raise exception 'order_bundle_id_frozen_after_payment' using errcode = '42501';
  end if;

  return NEW;
end;
$function$;

comment on function public.batata_orders_guard_money_cols() is
  'ZIP207: +checkout_attempt_id imutável JWT; INSERT null sem batata.allow_internal_order_cols';

-- ---------------------------------------------------------------------------
-- Dependência F-023: 204 introduziu h.order_id (coluna inexistente em holds).
-- Liga hold↔order via attempt_id = orders.checkout_attempt_id.
-- ---------------------------------------------------------------------------
create or replace function public.batata_product_held_qty(
  p_product_id uuid,
  p_exclude_order_id uuid default null,
  p_exclude_order_ids uuid[] default null
)
returns integer
language plpgsql
stable
security definer
set search_path = public
as $function$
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
      'cancelado', 'cancelled', 'rejected', 'expired'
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
    and h.covers_guaranteed = false
    and h.expires_at > timezone('utc', now());

  return v_held + v_live + v_raffle + v_tech;
end;
$function$;

comment on function public.batata_product_held_qty(uuid, uuid, uuid[]) is
  'ZIP207: hold↔order via attempt_id (sem h.order_id fantasma da 204)';

-- payment_in_progress: mesmo fantasma h.order_id (cirúrgico no apply se defn divergir)
-- Ver tool/reports/207-hotfix-p0/apply_held_fix_207.py

notify pgrst, 'reload schema';
