-- C1 missão: funds_hold_until no money-guard + REVOKE admin RPC de anon/PUBLIC.
-- Reversível: reaplicar def anterior + GRANT.

begin;

-- Patch mínimo: acrescentar funds_hold_until ao bloco money + deadlines.
-- Usa CREATE OR REPLACE com corpo PROD actual + 2 linhas.

create or replace function public.batata_orders_guard_money_cols()
 returns trigger
 language plpgsql
 security definer
 set search_path to 'public'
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
    if not v_internal then
      NEW.checkout_attempt_id := null;
      NEW.shipping_free_by_seller := false;
      NEW.shipping_cents_charged := null;
      NEW.dpd_accept_at := null;
      NEW.dpd_tracking_code := null;
      NEW.ship_clock_paused_at := null;
      NEW.shipped_at := null;
      NEW.funds_hold_until := null;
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
     or NEW.funds_hold_until is distinct from OLD.funds_hold_until
  then
    raise exception 'order_money_fields_immutable' using errcode = '42501';
  end if;

  v_old_st := lower(trim(coalesce(OLD.status, '')));
  v_paid := v_old_st in (
    'pago', 'enviado', 'entregue', 'concluido', 'premio_rifa',
    'pedido_devolucao', 'em_devolucao', 'devolucao_entregue',
    'disputa_devolucao_vendedor', 'devolvida'
  ) or coalesce(OLD.amount_paid_cents, 0) > 0
    or coalesce(OLD.stripe_payment_intent_id, '') <> '';

  -- C8-F-002: free shipping só vendedor (pré-pago) ou engine
  if NEW.shipping_free_by_seller is distinct from OLD.shipping_free_by_seller then
    if not v_internal then
      if v_uid is distinct from NEW.seller_id then
        raise exception 'order_shipping_free_seller_only' using errcode = '42501';
      end if;
      if v_paid then
        raise exception 'order_shipping_free_frozen' using errcode = '42501';
      end if;
    end if;
  end if;

  -- C7-F-021 / C8-F-005: campos de portes/DPD não escritos pelo buyer
  if not v_internal then
    if v_uid = NEW.buyer_id and v_uid is distinct from NEW.seller_id then
      if NEW.shipping_cents_charged is distinct from OLD.shipping_cents_charged
         or NEW.shipping_weight_kg is distinct from OLD.shipping_weight_kg
         or NEW.shipping_weight_band is distinct from OLD.shipping_weight_band
         or NEW.shipping_weight_charged_kg is distinct from OLD.shipping_weight_charged_kg
         or NEW.shipping_weight_charged_band is distinct from OLD.shipping_weight_charged_band
         or NEW.shipping_modality is distinct from OLD.shipping_modality
         or NEW.dpd_service is distinct from OLD.dpd_service
         or NEW.dpd_tracking_code is distinct from OLD.dpd_tracking_code
         or NEW.dpd_accept_at is distinct from OLD.dpd_accept_at
         or NEW.ship_clock_paused_at is distinct from OLD.ship_clock_paused_at
         or NEW.shipped_at is distinct from OLD.shipped_at
      then
        raise exception 'order_shipping_fields_immutable_buyer' using errcode = '42501';
      end if;
    end if;
    -- vendedor também não forja accept/tracking/shipped sem engine
    if NEW.dpd_accept_at is distinct from OLD.dpd_accept_at
       or NEW.dpd_tracking_code is distinct from OLD.dpd_tracking_code
       or NEW.shipped_at is distinct from OLD.shipped_at
       or NEW.ship_clock_paused_at is distinct from OLD.ship_clock_paused_at
       or NEW.shipping_cents_charged is distinct from OLD.shipping_cents_charged
    then
      if v_uid = NEW.seller_id then
        raise exception 'order_carrier_fields_server_only' using errcode = '42501';
      end if;
    end if;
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

  if v_paid and NEW.bundle_id is distinct from OLD.bundle_id then
    raise exception 'order_bundle_id_frozen_after_payment' using errcode = '42501';
  end if;


  -- ZIP216 C211-F-006 / C8-R01: peso imutável após pagamento
  if not v_internal and v_paid then
    if NEW.shipping_weight_kg is distinct from OLD.shipping_weight_kg
       or NEW.shipping_weight_band is distinct from OLD.shipping_weight_band
       or NEW.shipping_weight_charged_kg is distinct from OLD.shipping_weight_charged_kg
       or NEW.shipping_weight_charged_band is distinct from OLD.shipping_weight_charged_band
    then
      raise exception 'order_shipping_weight_frozen_after_payment' using errcode = '42501';
    end if;
  end if;

  -- ZIP216 C9-F-002 / C7-F-034: delivery_* e prazos (colunas reais)
  if not v_internal then
    if (
         OLD.delivery_snapshot_at is not null
         or v_paid
       )
       and (
         NEW.delivery_line1 is distinct from OLD.delivery_line1
         or NEW.delivery_line2 is distinct from OLD.delivery_line2
         or NEW.delivery_city is distinct from OLD.delivery_city
         or NEW.delivery_postal_code is distinct from OLD.delivery_postal_code
         or NEW.delivery_country is distinct from OLD.delivery_country
         or NEW.delivery_recipient_name is distinct from OLD.delivery_recipient_name
         or NEW.delivery_phone is distinct from OLD.delivery_phone
         or NEW.delivery_point_ref is distinct from OLD.delivery_point_ref
         or NEW.delivery_point_label is distinct from OLD.delivery_point_label
         or NEW.delivery_point_provider is distinct from OLD.delivery_point_provider
         or NEW.delivery_snapshot_at is distinct from OLD.delivery_snapshot_at
       ) then
      raise exception 'order_delivery_fields_immutable' using errcode = '42501';
    end if;
    if NEW.ship_by_at is distinct from OLD.ship_by_at
       or NEW.shipping_delta_status is distinct from OLD.shipping_delta_status
       or NEW.consumer_withdrawal_started_at is distinct from OLD.consumer_withdrawal_started_at
       or NEW.consumer_withdrawal_deadline_at is distinct from OLD.consumer_withdrawal_deadline_at
       or NEW.consumer_withdrawal_status is distinct from OLD.consumer_withdrawal_status
    then
      raise exception 'order_deadline_fields_server_only' using errcode = '42501';
    end if;
  end if;

  return NEW;
end;
$function$;

-- Admin RPCs: tirar anon/PUBLIC (authenticated fica — função deve gate batata_is_admin)
do $$
declare
  r record;
begin
  for r in
    select p.oid, p.proname, pg_get_function_identity_arguments(p.oid) as args
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname like 'batata_admin_%'
  loop
    begin
      execute format('revoke all on function public.%I(%s) from public, anon', r.proname, r.args);
    exception when others then
      raise notice 'revoke skip %: %', r.proname, sqlerrm;
    end;
  end loop;
end $$;

comment on function public.batata_commerce_guest_session_revoke(text) is
  'C1: bearer-token revoke. Possession of raw guest token (>=32) required; no JWT. Not world-writable without secret.';

notify pgrst, 'reload schema';
commit;
