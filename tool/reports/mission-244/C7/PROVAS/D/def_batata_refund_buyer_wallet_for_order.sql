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
