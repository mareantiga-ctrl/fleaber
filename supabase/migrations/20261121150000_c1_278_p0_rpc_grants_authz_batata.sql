-- Mission 278 / C3-277 P0+P1: least privilege on raffle/finance RPCs.
-- Preserves existing business logic; adds caller gates + tight GRANTs.

-- ---------------------------------------------------------------------------
-- 1) batata_raffle_seal_prize_stock — block JWT callers; revoke authenticated
-- ---------------------------------------------------------------------------
create or replace function public.batata_raffle_seal_prize_stock(p_raffle_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_role text := coalesce(auth.role(), '');
  v_raffle public.live_raffles%rowtype;
  v_li public.live_items%rowtype;
  v_product_id uuid;
  v_winners int := 0;
  v_stock int;
begin
  -- JWT roles must not seal stock; triggers/service run outside anon/authenticated.
  if v_role in ('anon', 'authenticated') then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if p_raffle_id is null then
    return jsonb_build_object('ok', false, 'error', 'missing_raffle');
  end if;

  select * into v_raffle from public.live_raffles where id = p_raffle_id;
  if v_raffle.id is null then
    return jsonb_build_object('ok', false, 'error', 'raffle_not_found');
  end if;
  if v_raffle.live_item_id is null then
    return jsonb_build_object('ok', true, 'skipped', true, 'reason', 'manual_prize');
  end if;

  select count(*)::int into v_winners
  from public.live_raffle_winners w
  where w.raffle_id = p_raffle_id;
  if v_winners < 1 then
    return jsonb_build_object('ok', false, 'error', 'no_winners');
  end if;

  select * into v_li from public.live_items where id = v_raffle.live_item_id;
  if v_li.id is null then
    return jsonb_build_object('ok', false, 'error', 'live_item_not_found');
  end if;

  v_product_id := coalesce(v_li.product_id, v_li.checkout_product_id);

  perform set_config('batata.mark_sold_internal', '1', true);
  update public.live_items
     set status = 'sold',
         is_active = false,
         updated_at = now()
   where id = v_li.id;
  perform set_config('batata.mark_sold_internal', '', true);

  if v_product_id is not null then
    select coalesce(quantity, 0) into v_stock
    from public.products where id = v_product_id for update;

    update public.products
       set quantity = greatest(coalesce(v_stock, 0) - v_winners, 0),
           is_sold = (greatest(coalesce(v_stock, 0) - v_winners, 0) < 1),
           list_on_marketplace = case
             when greatest(coalesce(v_stock, 0) - v_winners, 0) < 1 then false
             else list_on_marketplace
           end
     where id = v_product_id;
  end if;

  return jsonb_build_object(
    'ok', true,
    'product_id', v_product_id,
    'winners', v_winners,
    'live_item_id', v_li.id,
    'live_item_status', 'sold'
  );
end;
$function$;

revoke all on function public.batata_raffle_seal_prize_stock(uuid)
  from public, anon, authenticated;
grant execute on function public.batata_raffle_seal_prize_stock(uuid)
  to service_role;

-- ---------------------------------------------------------------------------
-- 2) batata_live_raffle_sync_product_qty — seller/staff/service
-- ---------------------------------------------------------------------------
create or replace function public.batata_live_raffle_sync_product_qty(
  p_raffle_id uuid,
  p_release boolean default false
)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_role text := coalesce(auth.role(), '');
  v_r public.live_raffles%rowtype;
  v_li public.live_items%rowtype;
  v_product_id uuid;
  v_hold int;
  v_before int;
  v_after int;
  v_already boolean;
begin
  select * into v_r from public.live_raffles where id = p_raffle_id;
  if v_r.id is null or v_r.live_item_id is null then
    return;
  end if;

  if v_role is distinct from 'service_role' then
    perform public.batata_live_raffle_assert_seller(v_r.live_id);
  end if;

  select * into v_li from public.live_items where id = v_r.live_item_id;
  if v_li.id is null then
    return;
  end if;

  v_product_id := v_li.product_id;
  if v_product_id is null then
    return;
  end if;

  v_hold := greatest(coalesce(v_r.winner_count, 1), 1);

  select exists (
    select 1
    from public.live_raffle_audit_log a
    where a.raffle_id = p_raffle_id
      and a.event_type = 'marketplace_qty_held'
  ) into v_already;

  if p_release then
    if not v_already then
      return;
    end if;
  else
    if v_already then
      return;
    end if;
  end if;

  select coalesce(quantity, 0) into v_before
  from public.products
  where id = v_product_id
  for update;

  if not found then
    return;
  end if;

  if p_release then
    if not v_already then
      return;
    end if;
    delete from public.live_raffle_audit_log
     where raffle_id = p_raffle_id
       and event_type = 'marketplace_qty_held';
    update public.products
       set is_sold = false,
           list_on_marketplace = true
     where id = v_product_id
       and coalesce(quantity, 0) > 0;
    v_after := v_before;
  else
    if v_already then
      return;
    end if;
    v_after := v_before;
    if v_before <= v_hold then
      update public.products
         set is_sold = true,
             list_on_marketplace = false
       where id = v_product_id;
      v_after := 0;
    end if;
    perform public.batata_live_raffle_audit(
      p_raffle_id,
      'marketplace_qty_held',
      jsonb_build_object(
        'product_id', v_product_id,
        'hold', v_hold,
        'quantity_unchanged', v_before,
        'hidden', v_before <= v_hold
      )
    );
  end if;

  raise log 'BATATA_STOCK raffle_sync raffle=% product=% hold=% release=% before=% after=%',
    p_raffle_id, v_product_id, v_hold, p_release, v_before, v_after;
end;
$function$;

revoke all on function public.batata_live_raffle_sync_product_qty(uuid, boolean)
  from public, anon;
grant execute on function public.batata_live_raffle_sync_product_qty(uuid, boolean)
  to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 3) batata_qualify_live_raffle_referral_visits — seller/staff/service
-- ---------------------------------------------------------------------------
create or replace function public.batata_qualify_live_raffle_referral_visits(p_live_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_role text := coalesce(auth.role(), '');
  v_visit record;
  v_link public.live_raffle_referral_links%rowtype;
  v_raffle public.live_raffles%rowtype;
  v_award jsonb;
  v_qualified int := 0;
begin
  if p_live_id is null then
    return jsonb_build_object('ok', false, 'error', 'live_required');
  end if;

  if v_role is distinct from 'service_role' then
    perform public.batata_live_raffle_assert_seller(p_live_id);
  end if;

  for v_visit in
    select v.*
    from public.live_raffle_referral_visits v
    where v.live_id = p_live_id
      and v.qualified_at is null
      and v.first_seen_at <= now() - interval '60 seconds'
  loop
    select * into v_link from public.live_raffle_referral_links where id = v_visit.link_id;
    if v_link.id is null then
      continue;
    end if;

    select * into v_raffle from public.live_raffles where id = v_link.raffle_id;
    if v_raffle.id is null or v_raffle.status <> 'active' then
      continue;
    end if;

    update public.live_raffle_referral_visits
    set qualified_at = now()
    where id = v_visit.id and qualified_at is null;

    if not found then
      continue;
    end if;

    if v_visit.referrer_awarded then
      continue;
    end if;

    v_award := public.batata_award_live_raffle_tickets(
      v_link.raffle_id,
      v_link.referrer_user_id,
      'referral',
      2,
      'referral_visit:' || v_visit.id::text
    );

    if coalesce(v_award->>'ok', 'false') = 'true' then
      update public.live_raffle_referral_visits
      set referrer_awarded = true
      where id = v_visit.id;

      perform public.batata_live_raffle_social_broadcast(
        p_live_id,
        coalesce(
          (select nullif(trim(p.full_name), '') from public.profiles p where p.id = v_link.referrer_user_id),
          'Alguém'
        ) || ' ganhou +2 rifas — visitante qualificado'
      );

      v_qualified := v_qualified + 1;
    end if;
  end loop;

  return jsonb_build_object('ok', true, 'qualified', v_qualified);
end;
$function$;

revoke all on function public.batata_qualify_live_raffle_referral_visits(uuid)
  from public, anon;
grant execute on function public.batata_qualify_live_raffle_referral_visits(uuid)
  to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 4) finalize refund — EXECUTE only service_role (body already gates)
-- ---------------------------------------------------------------------------
revoke all on function public.batata_finalize_stripe_order_refund(uuid, text, text, text, integer)
  from public, anon, authenticated;
grant execute on function public.batata_finalize_stripe_order_refund(uuid, text, text, text, integer)
  to service_role;

-- ---------------------------------------------------------------------------
-- 5) Wallet helpers — party scope (preserve aggregation logic)
-- ---------------------------------------------------------------------------
create or replace function public.batata_order_wallet_net_disbursed_eur(p_order_id uuid)
returns numeric
language plpgsql
stable
security definer
set search_path to 'public'
as $function$
declare
  v_role text := coalesce(auth.role(), '');
  v_uid uuid := auth.uid();
  v_buyer uuid;
  v_seller uuid;
  v_sum numeric := 0;
begin
  if p_order_id is null then
    return 0::numeric(12, 2);
  end if;

  select buyer_id, seller_id into v_buyer, v_seller
  from public.orders where id = p_order_id;
  if not found then
    return 0::numeric(12, 2);
  end if;

  if v_role is distinct from 'service_role'
     and v_uid is distinct from v_buyer
     and v_uid is distinct from v_seller
     and not coalesce(public.batata_is_admin(), false) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  select coalesce(sum(
    case
      when type in ('venda', 'reembolso') then amount
      when type = 'estorno' then -amount
      else 0
    end
  ), 0)
  into v_sum
  from public.wallet_transactions
  where order_id = p_order_id;

  return round(greatest(v_sum, 0), 2)::numeric(12, 2);
end;
$function$;

create or replace function public.batata_order_wallet_reembolso_cents(p_order_id uuid)
returns integer
language plpgsql
stable
security definer
set search_path to 'public'
as $function$
declare
  v_role text := coalesce(auth.role(), '');
  v_uid uuid := auth.uid();
  v_buyer uuid;
  v_seller uuid;
  v_eur numeric := 0;
begin
  if p_order_id is null then
    return 0;
  end if;

  select buyer_id, seller_id into v_buyer, v_seller
  from public.orders where id = p_order_id;
  if not found then
    return 0;
  end if;

  if v_role is distinct from 'service_role'
     and v_uid is distinct from v_buyer
     and v_uid is distinct from v_seller
     and not coalesce(public.batata_is_admin(), false) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  select coalesce(sum(
    case
      when type = 'reembolso' then amount
      when type = 'estorno' then -amount
      else 0
    end
  ), 0) into v_eur
  from public.wallet_transactions
  where order_id = p_order_id;
  return greatest(round(v_eur * 100), 0)::int;
end;
$function$;

revoke all on function public.batata_order_wallet_net_disbursed_eur(uuid)
  from public, anon;
revoke all on function public.batata_order_wallet_reembolso_cents(uuid)
  from public, anon;
grant execute on function public.batata_order_wallet_net_disbursed_eur(uuid)
  to authenticated, service_role;
grant execute on function public.batata_order_wallet_reembolso_cents(uuid)
  to authenticated, service_role;
