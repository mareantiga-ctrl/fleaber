-- SUPERSEDED BY ZIP224 — NÃO aplicar; ver tool/reports/224-fecho/APPLY_ORDER.md
-- SUPERSEDED BY ZIP223 — não aplicar isoladamente; usar migrations 2026111120*.sql (+ dispute/truncate de 193000 se ainda necessário).
-- ZIP222 / P1 — PREPARADO; NÃO aplicar em PROD sem autorização.
-- 1) Disputa parcial: anon não salta o gate do comprador (corpo PROD + gate).
-- 2) Sweep de attempts/holds Stripe expirados (cron).
-- 3) Revogar TRUNCATE / oráculos financeiros a anon.

-- ========== P1-D2-004 dispute gate ==========
create or replace function public.batata_process_partial_refund_dispute(
  p_order_id uuid,
  p_refund_percent numeric default null
)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_order public.orders%rowtype;
  v_total numeric;
  v_remaining numeric;
  v_percent numeric;
  v_refund numeric;
  v_commission numeric;
  v_seller_amount numeric;
  v_buyer_done boolean := false;
  v_seller_done boolean := false;
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_dispute public.order_disputes%rowtype;
  v_status text;
  v_platform boolean := false;
  v_captured boolean := false;
  v_h int;
begin
  perform set_config('batata.wallet_internal', '1', true);
  perform pg_advisory_xact_lock(
    ('x' || substr(md5(p_order_id::text), 1, 16))::bit(64)::bigint
  );

  if p_order_id is null then return false; end if;

  -- ZIP222: anon / role vazio nunca processa disputa.
  if v_role is distinct from 'authenticated'
     and v_role is distinct from 'service_role'
  then
    raise exception 'not_allowed' using errcode = '42501';
  end if;

  select * into v_order from public.orders where id = p_order_id for update;
  if not found or v_order.buyer_id is null or v_order.seller_id is null then
    return false;
  end if;

  if v_role = 'authenticated' then
    if v_uid is null or v_uid is distinct from v_order.buyer_id then
      raise exception 'not_allowed' using errcode = '42501';
    end if;
  end if;

  if v_order.wallet_refund_processed_at is not null then
    return false;
  end if;

  if coalesce(nullif(trim(v_order.stripe_refund_id), ''), '') <> '' then
    raise exception 'stripe_refund_already_exists';
  end if;

  v_status := lower(trim(coalesce(v_order.status, '')));
  if v_status not in (
    'pago', 'enviado', 'entregue', 'concluido',
    'pedido_devolucao', 'em_devolucao', 'devolucao_entregue',
    'disputa_devolucao_vendedor'
  ) then
    raise exception 'order_not_paid_for_refund';
  end if;

  v_platform := public.batata_is_platform_payment(v_order.payment_method);
  v_captured :=
    coalesce(v_order.amount_paid_cents, 0) > 0
    or coalesce(nullif(trim(v_order.stripe_payment_intent_id), ''), '') <> '';

  v_total := public.batata_order_wallet_base_eur(v_order);
  if v_total <= 0 then
    raise exception 'no_platform_funds_for_wallet_refund';
  end if;

  if v_order.wallet_release_processed_at is not null then
    perform public.batata_clawback_seller_wallet_for_order(v_order.id);
  end if;

  select * into v_order from public.orders where id = p_order_id for update;
  v_remaining := public.batata_order_wallet_remaining_eur(v_order);
  if v_remaining <= 0 then
    raise exception 'no_wallet_remaining_for_refund';
  end if;

  select * into v_dispute
  from public.order_disputes d
  where d.order_id = p_order_id
    and d.seller_refund_percent is not null
    and d.seller_refund_percent > 0
    and d.seller_offer_set_by is not null
    and d.seller_offer_set_by = v_order.seller_id
    and lower(coalesce(d.status, '')) is distinct from 'recusada'
    and lower(coalesce(d.seller_offer_type, '')) in (
      'partial_refund', 'return_and_partial_refund'
    )
  order by d.created_at desc limit 1;

  if not found then
    raise exception 'dispute_refund_offer_required';
  end if;

  v_percent := least(greatest(v_dispute.seller_refund_percent, 0), 100);
  -- p_refund_percent do cliente é ignorado (autoridade = oferta do vendedor).
  if p_refund_percent is not null then
    null;
  end if;

  if v_percent >= 100
     and v_platform
     and v_captured
     and coalesce(nullif(trim(v_order.stripe_refund_id), ''), '') = '' then
    raise exception 'dispute_full_refund_requires_stripe' using errcode = '42501';
  end if;

  if v_platform
     and v_captured
     and coalesce(nullif(trim(v_order.stripe_refund_id), ''), '') = ''
     and v_status in (
       'enviado', 'entregue', 'concluido',
       'pedido_devolucao', 'em_devolucao', 'devolucao_entregue',
       'disputa_devolucao_vendedor'
     ) then
    raise exception 'dispute_partial_refund_requires_stripe' using errcode = '42501';
  end if;

  v_refund := round(least(v_total, v_remaining) * v_percent / 100.0, 2);
  v_commission := public.batata_order_commission_amount(v_total);
  v_seller_amount := greatest(
    least(v_remaining - v_refund, greatest(v_total - v_refund - v_commission, 0)),
    0
  );

  if v_refund > 0 then
    v_buyer_done := public.batata_credit_wallet_once(
      v_order.buyer_id, v_order.id, v_refund, 'reembolso',
      'Reembolso parcial disputa #' || left(v_order.id::text, 8)
    );
  else
    v_buyer_done := true;
  end if;

  if v_seller_amount > 0 then
    v_seller_done := public.batata_credit_wallet_once(
      v_order.seller_id, v_order.id, v_seller_amount, 'venda',
      'Venda residual após disputa #' || left(v_order.id::text, 8)
    );
  else
    v_seller_done := true;
  end if;

  if v_buyer_done then
    update public.orders
    set wallet_refund_processed_at = now(),
        wallet_release_processed_at = coalesce(wallet_release_processed_at, now())
    where id = v_order.id;
  end if;

  return v_buyer_done and v_seller_done;
end;
$function$;

revoke all on function public.batata_process_partial_refund_dispute(uuid, numeric)
  from public, anon;
grant execute on function public.batata_process_partial_refund_dispute(uuid, numeric)
  to authenticated, service_role;

-- ========== D3-F-003 expire stale checkout ==========
create or replace function public.batata_expire_stale_commerce_checkouts(
  p_limit integer default 100
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_role text := coalesce(auth.role(), '');
  r record;
  v_n int := 0;
  v_holds int := 0;
  v_orders int := 0;
  v_h int;
  v_o int;
  v_lim int := greatest(1, least(coalesce(p_limit, 100), 500));
begin
  if v_role is distinct from 'service_role'
     and coalesce(current_setting('batata.commerce_engine', true), '') <> '1'
  then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  for r in
    select a.id
    from public.commerce_checkout_attempts a
    where a.expires_at is not null
      and a.expires_at < timezone('utc', now())
      and lower(trim(coalesce(a.status, ''))) in (
        'drafted',
        'payment_started_valid',
        'payment_processing',
        'awaiting_payment'
      )
    order by a.expires_at asc
    limit v_lim
    for update skip locked
  loop
    update public.commerce_checkout_holds
    set status = 'released',
        released_at = timezone('utc', now())
    where attempt_id = r.id
      and status = 'active';
    get diagnostics v_h = row_count;
    v_holds := v_holds + v_h;

    update public.commerce_checkout_attempts
    set status = 'timed_out',
        updated_at = timezone('utc', now())
    where id = r.id
      and status is distinct from 'payment_succeeded';

    update public.orders o
    set status = 'cancelado',
        expiry_reason = 'payment_processing'
    where o.checkout_attempt_id = r.id
      and lower(trim(coalesce(o.status, ''))) in (
        'reserva_pendente', 'pendente', 'aguarda_pagamento',
        'aguarda_confirmacao', 'reservado'
      );
    get diagnostics v_o = row_count;
    v_orders := v_orders + v_o;

    v_n := v_n + 1;
  end loop;

  return jsonb_build_object(
    'ok', true,
    'attempts_expired', v_n,
    'holds_released', v_holds,
    'orders_cancelled', v_orders
  );
end;
$function$;

revoke all on function public.batata_expire_stale_commerce_checkouts(integer)
  from public, anon, authenticated;
grant execute on function public.batata_expire_stale_commerce_checkouts(integer)
  to service_role;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    if exists (select 1 from cron.job where jobname = 'batata_expire_stale_commerce_checkouts') then
      perform cron.unschedule('batata_expire_stale_commerce_checkouts');
    end if;
    perform cron.schedule(
      'batata_expire_stale_commerce_checkouts',
      '*/10 * * * *',
      $$ select public.batata_expire_stale_commerce_checkouts(100); $$
    );
  end if;
exception when others then
  raise notice 'cron schedule deferred: %', sqlerrm;
end $$;

-- ========== P1-D2-005 TRUNCATE ==========
do $$
declare
  t text;
begin
  foreach t in array array[
    'orders', 'wallets', 'wallet_transactions', 'products',
    'product_bundles', 'live_tips', 'wallet_payout_ledger',
    'commerce_checkout_attempts', 'commerce_checkout_holds'
  ]
  loop
    begin
      execute format('revoke truncate on table public.%I from anon, authenticated, public', t);
    exception when undefined_table then
      null;
    when others then
      raise notice 'revoke truncate %: %', t, sqlerrm;
    end;
  end loop;
end $$;

-- ========== P1-D2-006 oráculos ==========
do $$
declare
  f text;
begin
  foreach f in array array[
    'batata_order_allows_seller_stripe_refund(uuid)',
    'batata_order_wallet_reembolso_cents(uuid)'
  ]
  loop
    begin
      execute format('revoke all on function public.%s from public, anon', f);
      execute format(
        'grant execute on function public.%s to authenticated, service_role',
        f
      );
    exception when others then
      raise notice 'oracle revoke %: %', f, sqlerrm;
    end;
  end loop;
end $$;

notify pgrst, 'reload schema';
