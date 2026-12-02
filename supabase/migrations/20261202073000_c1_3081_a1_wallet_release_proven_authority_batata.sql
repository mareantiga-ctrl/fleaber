-- C1-308.1 / A1b (DRAFT, nao aplicado em PROD pelo A1b) — release so com autoridade de pagamento provada.
-- TARGET: supabase/migrations/20261202073000_c1_3081_a1_wallet_release_proven_authority_batata.sql
-- Depende de: 20261202070100_c1_3081_a1_wallet_release_payment_authority_batata.sql (ja em PROD).
-- Provado em transaccao ROLLBACK: provas/A1_3081_RELEASE_MATRIX.json
-- Nao altera dados; nao cria creditos; nao enfraquece RLS/grants.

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
$function$;

REVOKE ALL ON FUNCTION public.batata_release_seller_wallet_for_order(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.batata_release_seller_wallet_for_order(uuid) TO authenticated, service_role;
NOTIFY pgrst, 'reload schema';
