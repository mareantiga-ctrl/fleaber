-- 321-C1 LM-01564 — finance quarantine enforcement (BATATA)
-- Blocks seller release / buyer wallet refund / seller Stripe refund allow when order quarantined.
BEGIN;

-- LM-01564 / 321-C1: finance quarantine must block money movement (not ledger-only).
create or replace function public.batata_order_is_finance_quarantined(p_order_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'public'
as $q$
  select case
    when p_order_id is null then false
    else exists (
      select 1 from public.ops_finance_quarantine q
      where q.order_id = p_order_id
    )
    or exists (
      select 1 from public.batata_finance_quarantine q
      where q.order_id = p_order_id
    )
  end;
$q$;

revoke all on function public.batata_order_is_finance_quarantined(uuid) from public;
grant execute on function public.batata_order_is_finance_quarantined(uuid)
  to authenticated, service_role;

comment on function public.batata_order_is_finance_quarantined(uuid) is
  '321/LM-01564: true if order_id is in ops_ or batata_ finance quarantine ledgers.';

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
  perform set_config('batata.allow_internal_order_cols', '1', true);
  perform pg_advisory_xact_lock(
    ('x' || substr(md5(p_order_id::text), 1, 16))::bit(64)::bigint
  );

  select * into v_order from public.orders where id = p_order_id for update;
  
  if public.batata_order_is_finance_quarantined(p_order_id) then
    return false;
  end if;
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

  -- C1-308.1 / F-A1-308-02: autoridade de pagamento explícita (legado/fixture).
  -- Sem cents + sem PI + sem método → nunca creditar (marca processado).
  if coalesce(v_order.amount_paid_cents, 0) <= 0
     and coalesce(nullif(trim(v_order.stripe_payment_intent_id), ''), '') = ''
     and coalesce(nullif(trim(v_order.payment_method), ''), '') = '' then
    update public.orders
    set wallet_release_processed_at = now()
    where id = v_order.id and wallet_release_processed_at is null;
    return false;
  end if;

  -- Fixture sintético 280.1 (PI inexistente no Stripe) — não creditar.
  if coalesce(v_order.stripe_payment_intent_id, '') like 'pi_test_2801_%' then
    update public.orders
    set wallet_release_processed_at = now()
    where id = v_order.id and wallet_release_processed_at is null;
    return false;
  end if;

  -- C1-308.1 / A1b: autoridade de pagamento PROVADA (reforço do guard 070100).
  -- Credita so se: cents>0 E (PI com forma real do Stripe 'pi_<alnum>' OU checkout session presente).
  -- Bloqueia: cents sem PI/CS; PI fixture (pi_test_*, pi_qa*, ... contem '_' apos 'pi_').
  -- Efeito: marca wallet_release_processed_at (nao credita; historico preservado; sem force de saldo).
  if coalesce(v_order.amount_paid_cents, 0) <= 0
     or not (
       coalesce(v_order.stripe_payment_intent_id, '') ~ '^pi_[A-Za-z0-9]+$'
       or coalesce(nullif(trim(v_order.stripe_checkout_session_id), ''), '') <> ''
     ) then
    update public.orders
    set wallet_release_processed_at = now()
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
    begin
      perform public.batata_notify_wallet_funds_released(
        v_order.seller_id, v_order.id, v_amount
      );
    exception when others then
      raise warning 'wallet_notify_failed order=% err=%', v_order.id, SQLERRM;
    end;
  end if;
  return v_done;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.batata_refund_buyer_wallet_for_order(p_order_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_order public.orders%rowtype;
  v_amount numeric;
  v_base numeric;
  v_remaining numeric;
  v_label_fee numeric := 0;
  v_done boolean;
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_dispute record;
  v_cleared int;
  v_platform boolean := false;
  v_captured boolean := false;
  v_clawed numeric := 0;
  v_need_claw numeric := 0;
  v_credited numeric := 0;
  v_estornado numeric := 0;
begin
  perform set_config('batata.wallet_internal', '1', true);
  perform set_config('batata.allow_internal_order_cols', '1', true);
  perform pg_advisory_xact_lock(
    ('x' || substr(md5(p_order_id::text), 1, 16))::bit(64)::bigint
  );

  select * into v_order from public.orders where id = p_order_id for update;
  
  if public.batata_order_is_finance_quarantined(p_order_id) then
    return false;
  end if;
if not found or v_order.buyer_id is null then
    return false;
  end if;

  if v_role = 'authenticated' then
    if v_uid is null then return false; end if;
    if v_uid is distinct from v_order.buyer_id
       and v_uid is distinct from v_order.seller_id
       and not public.batata_is_admin() then
      return false;
    end if;
  end if;

  if lower(coalesce(v_order.status, '')) <> 'devolvida' then
    return false;
  end if;

  if v_order.wallet_refund_processed_at is not null then
    return false;
  end if;

  v_platform := public.batata_is_platform_payment(v_order.payment_method);
  v_captured :=
    coalesce(v_order.amount_paid_cents, 0) > 0
    or coalesce(nullif(trim(v_order.stripe_payment_intent_id), ''), '') <> '';

  -- Captura Stripe oficial já refundida: clawback + marca, sem mint wallet
  if coalesce(nullif(trim(v_order.stripe_refund_id), ''), '') <> '' then
    perform public.batata_clawback_seller_wallet_for_order(v_order.id);
    update public.orders
    set wallet_refund_processed_at = now(),
        returned_at = coalesce(returned_at, now()),
        wallet_release_processed_at = coalesce(wallet_release_processed_at, now())
    where id = v_order.id and wallet_refund_processed_at is null;
    get diagnostics v_cleared = row_count;
    return v_cleared > 0;
  end if;

  -- I-P0: pagamento plataforma capturado SEM refund Stripe → NÃO mintar carteira comprador.
  -- Clawback tenta recuperar; se falhar (já levantou), fica sem processar (Edge/admin Stripe).
  if v_platform and v_captured then
    select coalesce(sum(amount), 0) into v_credited
    from public.wallet_transactions
    where order_id = v_order.id
      and wallet_id = v_order.seller_id
      and type = 'venda';
    select coalesce(sum(amount), 0) into v_estornado
    from public.wallet_transactions
    where order_id = v_order.id
      and wallet_id = v_order.seller_id
      and type = 'estorno';
    v_need_claw := greatest(v_credited - v_estornado, 0);

    v_clawed := public.batata_clawback_seller_wallet_for_order(v_order.id);

    if v_need_claw > 0 and coalesce(v_clawed, 0) < v_need_claw then
      -- Seller já tirou o dinheiro: não criar passivo na carteira do buyer
      return false;
    end if;

    -- Sem mint; marca processado só se não havia credit seller a recuperar
    -- OU clawback completo. Buyer recupera via Stripe refund-order (não wallet).
    if v_need_claw = 0 or coalesce(v_clawed, 0) >= v_need_claw then
      update public.orders
      set wallet_refund_processed_at = now(),
          returned_at = coalesce(returned_at, now()),
          wallet_release_processed_at = coalesce(wallet_release_processed_at, now())
      where id = v_order.id and wallet_refund_processed_at is null;
      get diagnostics v_cleared = row_count;
      return v_cleared > 0;
    end if;
    return false;
  end if;

  v_base := public.batata_order_wallet_base_eur(v_order);
  if v_base <= 0 then
    update public.orders
    set wallet_refund_processed_at = now(),
        returned_at = coalesce(returned_at, now()),
        wallet_release_processed_at = coalesce(wallet_release_processed_at, now())
    where id = v_order.id and wallet_refund_processed_at is null;
    get diagnostics v_cleared = row_count;
    return v_cleared > 0;
  end if;

  -- Off-platform / sem captura: clawback + credit buyer (fluxo mão / MB WAY wallet)
  v_clawed := public.batata_clawback_seller_wallet_for_order(v_order.id);

  select coalesce(sum(amount), 0) into v_credited
  from public.wallet_transactions
  where order_id = v_order.id
    and wallet_id = v_order.seller_id
    and type = 'venda';
  select coalesce(sum(amount), 0) into v_estornado
  from public.wallet_transactions
  where order_id = v_order.id
    and wallet_id = v_order.seller_id
    and type = 'estorno';
  v_need_claw := greatest(v_credited - v_estornado, 0);
  if v_need_claw > 0 then
    -- Ainda falta clawback: não mintar buyer
    return false;
  end if;

  delete from public.fleaber_commissions
  where order_id = v_order.id and source = 'protection_fee';

  select * into v_order from public.orders where id = p_order_id;
  v_remaining := public.batata_order_wallet_remaining_eur(v_order);
  v_amount := least(v_base, v_remaining);

  select od.seller_pays_return_shipping, od.return_label_created_at, od.buyer_decision
    into v_dispute
  from public.order_disputes od
  where od.order_id = v_order.id
  order by od.created_at desc limit 1;

  if found
     and coalesce(v_dispute.seller_pays_return_shipping, false) = false
     and v_dispute.return_label_created_at is not null
     and coalesce(v_dispute.buyer_decision, '') = 'accepted_return'
  then
    v_label_fee := 3.50;
  end if;

  if v_label_fee > 0 then
    v_amount := greatest(v_amount - v_label_fee, 0);
  end if;

  v_remaining := public.batata_order_wallet_remaining_eur(v_order);
  v_amount := least(v_amount, v_remaining);

  if v_amount <= 0 then
    update public.orders
    set wallet_refund_processed_at = now(),
        returned_at = coalesce(returned_at, now()),
        wallet_release_processed_at = coalesce(wallet_release_processed_at, now())
    where id = v_order.id;
    return true;
  end if;

  v_done := public.batata_credit_wallet_once(
    v_order.buyer_id, v_order.id, v_amount, 'reembolso',
    case when v_label_fee > 0 then
      'Reembolso Encomenda #' || left(v_order.id::text, 8)
        || ' (abatida etiqueta ' || to_char(v_label_fee, 'FM999990.00') || ' €)'
    else
      'Reembolso Encomenda #' || left(v_order.id::text, 8)
    end
  );

  if v_done then
    update public.orders
    set wallet_refund_processed_at = now(),
        returned_at = coalesce(returned_at, now()),
        wallet_release_processed_at = coalesce(wallet_release_processed_at, now())
    where id = v_order.id;
  end if;
  return v_done;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.batata_order_allows_seller_stripe_refund(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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

  if public.batata_order_is_finance_quarantined(p_order_id) then
    return jsonb_build_object('ok', false, 'error', 'order_finance_quarantined');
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
$function$
;

COMMIT;
