-- ZIP 209 — fecho OPEN: C7-F-011 / F-024 / F-027 / C6-F-006

-- ---------------------------------------------------------------------------
-- C7-F-011: cooldown — NUNCA usar current_user em SECURITY DEFINER
-- (current_user = postgres → raise nunca disparava)
-- ---------------------------------------------------------------------------
create or replace function public.batata_lrr_guard_cancel_cooldown()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_role text := coalesce(auth.role(), '');
  v_seller uuid;
begin
  if (
        (TG_OP = 'INSERT' and NEW.status = 'accepted')
        or (
          TG_OP = 'UPDATE'
          and OLD.status is distinct from 'accepted'
          and NEW.status = 'accepted'
        )
      )
     and coalesce(NEW.request_kind, '') in ('guaranteed', 'approval_pending')
     and NEW.buyer_id is not null then
    v_seller := NEW.seller_id;
    if v_seller is null then
      begin
        select coalesce(l.seller_id, l.vendedor_id) into v_seller
        from public.live_items li
        join public.lives l on l.id = li.live_id
        where li.id = NEW.live_item_id;
      exception when others then
        v_seller := null;
      end;
    end if;
    if v_seller is not null
       and public.batata_buyer_cancel_cooldown_active(NEW.buyer_id, v_seller) then
      -- Só service_role (admin/repair). JWT + commerce_engine NÃO bypass
      -- (ver também 20261111161000_c1_209_cooldown_no_engine_bypass_batata.sql).
      if v_role is distinct from 'service_role' then
        raise exception 'buyer_cancel_cooldown' using errcode = 'P0001';
      end if;
    end if;
  end if;
  return NEW;
end;
$function$;

comment on function public.batata_lrr_guard_cancel_cooldown() is
  'ZIP209 C7-F-011: cooldown via auth.role — sem current_user; sem bypass commerce_engine';

-- Garantir trigger cobre INSERT+UPDATE
drop trigger if exists trg_batata_lrr_guard_cancel_cooldown on public.live_reservation_requests;
create trigger trg_batata_lrr_guard_cancel_cooldown
  before insert or update of status on public.live_reservation_requests
  for each row execute function public.batata_lrr_guard_cancel_cooldown();

-- ---------------------------------------------------------------------------
-- C7-F-024: congelar quote_fingerprint + pay_expires_at após cotação
-- ---------------------------------------------------------------------------
create or replace function public.batata_product_bundles_guard_write()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_internal boolean := false;
  v_quoted boolean := false;
  v_new_st text;
  v_old_st text;
  v_sub numeric(12, 2);
  v_pct numeric(12, 2);
  v_disc numeric(12, 2);
  v_bad int := 0;
  v_dead int := 0;
begin
  v_internal :=
    coalesce(current_setting('batata.allow_internal_order_cols', true), '') = '1'
    or coalesce(current_setting('batata.commerce_engine', true), '') = '1'
    or coalesce(current_setting('batata.commerce_confirm', true), '') = '1'
    or v_role = 'service_role';

  if v_uid is null or v_role is distinct from 'authenticated' then
    return NEW;
  end if;

  if TG_OP = 'INSERT' then
    if not v_internal then
      NEW.quote_fingerprint := null;
      NEW.pay_expires_at := null;
      NEW.articles_cents := null;
      NEW.shipping_cents := null;
      NEW.protection_cents := null;
      NEW.grand_total_cents := null;
      NEW.checkout_attempt_id := null;
    end if;
    return NEW;
  end if;

  -- identidade
  NEW.buyer_id := OLD.buyer_id;
  NEW.seller_id := OLD.seller_id;
  NEW.product_ids := OLD.product_ids;

  v_new_st := lower(trim(coalesce(NEW.status, '')));
  v_old_st := lower(trim(coalesce(OLD.status, '')));

  v_quoted := v_old_st in (
    'awaiting_payment', 'accepted', 'purchased', 'paid', 'pago',
    'rejected', 'cancelled', 'cancelado', 'expired'
  ) or (
    OLD.grand_total_cents is not null
    or OLD.articles_cents is not null
    or OLD.quote_fingerprint is not null
  );

  if v_quoted and not v_internal then
    NEW.articles_cents := OLD.articles_cents;
    NEW.shipping_cents := OLD.shipping_cents;
    NEW.protection_cents := OLD.protection_cents;
    NEW.grand_total_cents := OLD.grand_total_cents;
    -- C7-F-024
    NEW.quote_fingerprint := OLD.quote_fingerprint;
    NEW.pay_expires_at := OLD.pay_expires_at;
  elsif not v_internal then
    if v_uid is distinct from OLD.seller_id then
      NEW.articles_cents := OLD.articles_cents;
      NEW.shipping_cents := OLD.shipping_cents;
      NEW.protection_cents := OLD.protection_cents;
      NEW.grand_total_cents := OLD.grand_total_cents;
      NEW.quote_fingerprint := OLD.quote_fingerprint;
      NEW.pay_expires_at := OLD.pay_expires_at;
    else
      NEW.articles_cents := OLD.articles_cents;
      NEW.shipping_cents := OLD.shipping_cents;
      NEW.protection_cents := OLD.protection_cents;
      NEW.grand_total_cents := OLD.grand_total_cents;
      NEW.quote_fingerprint := OLD.quote_fingerprint;
      NEW.pay_expires_at := OLD.pay_expires_at;
    end if;
  end if;

  if not v_internal then
    if NEW.checkout_attempt_id is distinct from OLD.checkout_attempt_id then
      raise exception 'bundle_checkout_attempt_immutable' using errcode = '42501';
    end if;
    if v_quoted and (
         NEW.quote_fingerprint is distinct from OLD.quote_fingerprint
         or NEW.pay_expires_at is distinct from OLD.pay_expires_at
       ) then
      raise exception 'bundle_quote_seal_immutable' using errcode = '42501';
    end if;
  end if;

  if v_new_st is distinct from v_old_st then
    if v_new_st = 'accepted' then
      raise exception 'bundle_use_confirm_quote_rpc' using errcode = 'P0001';
    end if;
    if v_new_st = 'awaiting_payment' and v_uid is distinct from OLD.seller_id then
      raise exception 'bundle_quote_seller_only' using errcode = '42501';
    end if;
    if v_new_st in ('rejected', 'cancelled', 'cancelado', 'expired')
       and v_uid is distinct from OLD.seller_id
       and v_uid is distinct from OLD.buyer_id then
      raise exception 'bundle_status_not_party' using errcode = '42501';
    end if;
  end if;

  if v_uid is distinct from OLD.seller_id then
    NEW.discount_pct := OLD.discount_pct;
    NEW.discount_eur := OLD.discount_eur;
    NEW.subtotal_eur := OLD.subtotal_eur;
    NEW.total_eur := OLD.total_eur;
  else
    if v_quoted then
      NEW.discount_pct := OLD.discount_pct;
      NEW.discount_eur := OLD.discount_eur;
      NEW.subtotal_eur := OLD.subtotal_eur;
      NEW.total_eur := OLD.total_eur;
    else
      v_sub := public.batata_product_bundles_catalog_subtotal(OLD.product_ids);
      if coalesce(v_sub, 0) <= 0 then
        NEW.total_eur := OLD.total_eur;
        NEW.subtotal_eur := OLD.subtotal_eur;
        NEW.discount_pct := OLD.discount_pct;
        NEW.discount_eur := OLD.discount_eur;
      else
        v_pct := least(greatest(coalesce(NEW.discount_pct, OLD.discount_pct, 0), 0), 50);
        v_disc := round(v_sub * (v_pct / 100.0), 2);
        NEW.subtotal_eur := v_sub;
        NEW.discount_pct := v_pct;
        NEW.discount_eur := v_disc;
        NEW.total_eur := greatest(v_sub - v_disc, 0);
      end if;
    end if;
  end if;

  if v_old_st in (
    'awaiting_payment', 'accepted', 'rejected', 'cancelled', 'cancelado',
    'expired', 'purchased'
  ) and v_new_st is distinct from v_old_st then
    if not (
      (v_old_st = 'awaiting_payment' and v_new_st in ('pending', 'cancelled', 'expired', 'purchased'))
      or (v_old_st = 'pending' and v_new_st in ('awaiting_payment', 'cancelled', 'expired'))
      or (v_new_st in ('cancelled', 'expired', 'purchased'))
    ) then
      NEW.status := OLD.status;
      NEW.total_eur := OLD.total_eur;
      NEW.subtotal_eur := OLD.subtotal_eur;
      NEW.discount_pct := OLD.discount_pct;
      NEW.discount_eur := OLD.discount_eur;
      NEW.articles_cents := OLD.articles_cents;
      NEW.shipping_cents := OLD.shipping_cents;
      NEW.protection_cents := OLD.protection_cents;
      NEW.grand_total_cents := OLD.grand_total_cents;
      NEW.quote_fingerprint := OLD.quote_fingerprint;
      NEW.pay_expires_at := OLD.pay_expires_at;
    end if;
  end if;

  return NEW;
end;
$function$;

comment on function public.batata_product_bundles_guard_write() is
  'ZIP209 C7-F-024: fingerprint/pay_expires congelados pós-cotação';

-- ---------------------------------------------------------------------------
-- C7-F-027: capacidade LRR — Σ orders do buyer no live_item ≤ Σ accepted LRR qty
-- ---------------------------------------------------------------------------
create or replace function public.batata_orders_guard_lrr_capacity()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_cap int := 0;
  v_used int := 0;
  v_need int := 0;
  v_st text;
begin
  if v_role = 'service_role'
     or coalesce(current_setting('batata.commerce_engine', true), '') = '1'
     or coalesce(current_setting('batata.allow_internal_order_cols', true), '') = '1' then
    return NEW;
  end if;

  if NEW.live_item_id is null or NEW.buyer_id is null then
    return NEW;
  end if;

  v_st := lower(trim(coalesce(NEW.status, '')));
  if not public.batata_order_status_holds_product_qty(v_st)
     and v_st not in ('reserva_pendente', 'pendente', 'aguarda_pagamento') then
    return NEW;
  end if;

  select coalesce(sum(greatest(coalesce(r.requested_qty, 1), 1)), 0)::int
    into v_cap
  from public.live_reservation_requests r
  where r.live_item_id = NEW.live_item_id
    and r.buyer_id = NEW.buyer_id
    and r.status = 'accepted'
    and coalesce(r.request_kind, '') is distinct from 'bag_hold_none';

  -- Sem LRR accepted: não aplicar este tecto (fluxo marketplace normal)
  if v_cap < 1 then
    return NEW;
  end if;

  select coalesce(sum(greatest(coalesce(o.quantity, 1), 1)), 0)::int
    into v_used
  from public.orders o
  where o.live_item_id = NEW.live_item_id
    and o.buyer_id = NEW.buyer_id
    and (TG_OP = 'INSERT' or o.id is distinct from NEW.id)
    and coalesce(o.status, '') not in (
      'cancelado', 'cancelled', 'rejected', 'expired'
    )
    and (
      public.batata_order_status_holds_product_qty(o.status)
      or lower(trim(coalesce(o.status, ''))) in (
        'reserva_pendente', 'pendente', 'aguarda_pagamento'
      )
    );

  v_need := greatest(coalesce(NEW.quantity, 1), 1);
  if v_used + v_need > v_cap then
    raise exception 'order_lrr_capacity_exceeded' using errcode = '23514';
  end if;

  return NEW;
end;
$function$;

drop trigger if exists trg_batata_orders_guard_lrr_capacity on public.orders;
create trigger trg_batata_orders_guard_lrr_capacity
  before insert or update of quantity, status, live_item_id, buyer_id on public.orders
  for each row execute function public.batata_orders_guard_lrr_capacity();

-- ---------------------------------------------------------------------------
-- C6-F-006: sales_suspended — sem oráculo de risco wallet para terceiros
-- ---------------------------------------------------------------------------
create or replace function public.seller_trade_public_info(p_seller_ids uuid[])
returns table (
  user_id uuid,
  is_professional boolean,
  professional_verified boolean,
  trade_name text,
  city text,
  country text,
  contact_email text,
  contact_phone text,
  sales_suspended boolean
)
language plpgsql
stable
security definer
set search_path = public
as $function$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
begin
  return query
  select
    s.id as user_id,
    (coalesce(t.verification_status, 'none') = 'verified') as is_professional,
    (coalesce(t.verification_status, 'none') = 'verified') as professional_verified,
    case when coalesce(t.verification_status, 'none') = 'verified'
      then nullif(trim(t.trade_name), '') else null end as trade_name,
    case when coalesce(t.verification_status, 'none') = 'verified'
      then nullif(trim(t.city), '') else null end as city,
    case when coalesce(t.verification_status, 'none') = 'verified'
      then coalesce(nullif(trim(t.country), ''), 'PT') else null end as country,
    null::text as contact_email,
    null::text as contact_phone,
    case
      when v_role = 'service_role' or (v_uid is not null and v_uid = s.id) then
        (
          (
            coalesce(t.is_trader, false)
            and coalesce(t.verification_status, 'none') <> 'verified'
          )
          or exists (
            select 1 from public.wallets w
            where w.id = s.id
              and coalesce(w.risk_status, 'clear') in (
                'risk_hold', 'under_review', 'permanent_ban'
              )
          )
        )
      else
        -- público: só sinal profissional não verificado (sem wallet risk)
        (
          coalesce(t.is_trader, false)
          and coalesce(t.verification_status, 'none') <> 'verified'
        )
    end as sales_suspended
  from unnest(p_seller_ids) as s(id)
  left join public.seller_trade_profiles t on t.user_id = s.id;
end;
$function$;

comment on function public.seller_trade_public_info(uuid[]) is
  'ZIP209 C6-F-006: sales_suspended com risco wallet só self/service';

notify pgrst, 'reload schema';
