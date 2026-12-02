-- ZIP 216 — P0: clawback authz · weight spoof · bundle purchased · pickup PUDO
-- BATATA: alterações mínimas; sem reopen off_platform; sem LIVE.

-- ---------------------------------------------------------------------------
-- C7-F-032: clawback — só service_role via RPC; trigger disputa continua
-- (owner EXECUTE). Exige disputa aberta associada à encomenda.
-- ---------------------------------------------------------------------------
create or replace function public.batata_clawback_seller_release_for_dispute(p_order_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_order public.orders%rowtype;
  v_amt numeric := 0;
  v_role text := coalesce(auth.role(), '');
  v_uid uuid := auth.uid();
  v_has_open_dispute boolean := false;
  v_dispute_engine boolean :=
    coalesce(current_setting('batata.dispute_engine', true), '') = '1';
begin
  if p_order_id is null then
    return false;
  end if;

  -- RPC directa: apenas service_role (EXECUTE revogado a anon/authenticated).
  -- Trigger de disputa define batata.dispute_engine=1 (BEFORE INSERT — a linha
  -- ainda não existe; não exigir EXISTS aqui nesse caminho).
  if v_role is distinct from 'service_role' and not v_dispute_engine then
    raise exception 'clawback_forbidden' using errcode = '42501';
  end if;

  if v_role = 'service_role' and not v_dispute_engine then
    select exists (
      select 1
      from public.order_disputes d
      where d.order_id = p_order_id
        and lower(trim(coalesce(d.status, ''))) is distinct from 'recusada'
        and lower(trim(coalesce(d.status, ''))) is distinct from 'resolvida'
        and lower(trim(coalesce(d.status, ''))) is distinct from 'fechada'
    ) into v_has_open_dispute;
    if not v_has_open_dispute then
      raise exception 'clawback_requires_open_dispute' using errcode = '42501';
    end if;
  end if;

  perform set_config('batata.wallet_internal', '1', true);
  perform pg_advisory_xact_lock(
    ('x' || substr(md5(p_order_id::text), 1, 16))::bit(64)::bigint
  );

  select * into v_order from public.orders where id = p_order_id for update;
  if v_order.id is null or v_order.wallet_release_processed_at is null then
    return false;
  end if;

  select coalesce(sum(amount), 0) into v_amt
  from public.wallet_transactions
  where order_id = p_order_id
    and type = 'venda'
    and amount > 0;

  if v_amt <= 0 then
    return false;
  end if;

  if exists (
    select 1 from public.wallet_transactions
    where order_id = p_order_id
      and type = 'estorno'
      and amount >= v_amt
  ) then
    return false;
  end if;

  insert into public.wallet_transactions (
    wallet_id, order_id, amount, type, description
  ) values (
    v_order.seller_id,
    p_order_id,
    v_amt,
    'estorno',
    'Clawback: disputa aberta após libertação'
  );

  update public.wallets
     set balance = round(balance - v_amt, 2)
   where id = v_order.seller_id;

  update public.orders
     set wallet_release_processed_at = null
   where id = p_order_id;

  return true;
end;
$function$;

comment on function public.batata_clawback_seller_release_for_dispute(uuid) is
  'ZIP216 C7-F-032: clawback só service_role RPC ou dispute_engine+disputa aberta';

revoke all on function public.batata_clawback_seller_release_for_dispute(uuid)
  from public, anon, authenticated;
grant execute on function public.batata_clawback_seller_release_for_dispute(uuid)
  to service_role;

create or replace function public.batata_order_disputes_guard_release_lock()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_released timestamptz;
begin
  if NEW.order_id is null then
    return NEW;
  end if;

  perform pg_advisory_xact_lock(
    ('x' || substr(md5(NEW.order_id::text), 1, 16))::bit(64)::bigint
  );

  select wallet_release_processed_at into v_released
  from public.orders
  where id = NEW.order_id
  for update;

  if v_released is not null then
    perform set_config('batata.dispute_engine', '1', true);
    perform public.batata_clawback_seller_release_for_dispute(NEW.order_id);
  end if;

  return NEW;
end;
$fn$;

-- ---------------------------------------------------------------------------
-- C8-213-N01: peso de portes — ignorar flags cliente; catálogo primeiro
-- C8-213-N03: pickup sem PUDO → erro (não €0)
-- ---------------------------------------------------------------------------
create or replace function public.batata_commerce_quote_shipping_cents(
  p_shipping_method text,
  p_lines jsonb default null,
  p_delivery jsonb default null
)
returns integer
language plpgsql
stable
security definer
set search_path = public
as $function$
declare
  m text := lower(trim(coalesce(p_shipping_method, '')));
  v_hand boolean := false;
  v_carrier boolean := false;
  v_modality text;
  v_kg numeric;
  v_band text;
  v_quote jsonb;
  v_cents int;
  v_ref text;
  v_allow_override boolean := false;
  v_trust_delivery_weight boolean := false;
  v_role text := coalesce(auth.role(), '');
begin
  if m = '' then
    raise exception 'invalid_shipping_method' using errcode = '22023';
  end if;

  v_allow_override :=
    v_role = 'service_role'
    or coalesce(current_setting('batata.allow_shipping_override', true), '') = '1'
    or coalesce(current_setting('batata.commerce_engine', true), '') = '1';

  if p_delivery is not null
     and nullif(trim(coalesce(p_delivery->>'shipping_cents_override', '')), '') is not null then
    if not v_allow_override then
      raise exception 'shipping_override_forbidden' using errcode = '42501';
    end if;
    v_cents := (p_delivery->>'shipping_cents_override')::int;
    if v_cents is null or v_cents < 0 then
      raise exception 'invalid_shipping_amount' using errcode = '22023';
    end if;
    return v_cents;
  end if;

  v_hand := m in (
    'hand', 'mao', 'mão', 'entrega_mao', 'entrega_mão',
    'entrega em mao', 'entrega em mão', 'levantamento',
    'entrega em mão (€0.00)', 'entrega em mao (€0.00)'
  );

  -- pickup NÃO é mão gratuita: exige ponto PUDO
  if m = 'pickup' then
    v_hand := false;
    v_ref := nullif(trim(coalesce(p_delivery->>'delivery_point_ref', '')), '');
    if v_ref is null then
      raise exception 'pickup_point_required' using errcode = '22023';
    end if;
    v_carrier := true;
  end if;

  if m like '%transportadora%' or m like '%dpd%' or m like '%carrier%'
     or m like '%3.50%' or m like '%3,50%' then
    v_hand := false;
    v_carrier := true;
  end if;

  if v_hand and not v_carrier then
    return 0;
  end if;

  if not v_carrier and not (
    m in ('carrier', 'transportadora', 'ctt', 'correios', 'dpd', 'envio dpd', 'pickup')
    or m like '%transportadora%' or m like '%carrier%' or m like '%dpd%'
  ) then
    return public.batata_commerce_shipping_cents(p_shipping_method);
  end if;

  v_ref := nullif(trim(coalesce(p_delivery->>'delivery_point_ref', '')), '');
  v_modality := lower(trim(coalesce(
    nullif(p_delivery->>'shipping_modality', ''),
    nullif(p_delivery->>'dpd_service', ''),
    case when v_ref is not null then 'shop_to_shop' else 'shop_to_shop' end
  )));
  if v_modality not in ('shop_to_shop', 'shop_to_home') then
    v_modality := 'shop_to_shop';
  end if;

  -- C8-213-N01: NUNCA confiar em seller_confirmed_weight / use_delivery_weight
  -- vindos do cliente. Só service_role / allow_shipping_override / engine seller.
  v_trust_delivery_weight :=
    v_role = 'service_role'
    or coalesce(current_setting('batata.allow_shipping_override', true), '') = '1';

  -- peso do catálogo (max das linhas) — fonte autorizada
  select max(p.shipping_weight_kg)
    into v_kg
  from jsonb_array_elements(coalesce(p_lines, '[]'::jsonb)) e
  join public.products p
    on p.id = nullif(trim(coalesce(e->>'product_id', '')), '')::uuid
  where p.shipping_weight_kg is not null;

  if v_kg is null and v_trust_delivery_weight then
    v_kg := nullif(trim(coalesce(p_delivery->>'shipping_weight_kg', '')), '')::numeric;
    v_band := nullif(trim(coalesce(p_delivery->>'shipping_weight_band', '')), '');
  else
    -- band derivado do kg de catálogo; ignora band spoof do cliente
    v_band := null;
  end if;

  v_quote := public.batata_dpd_quote_shipping(v_modality, v_kg, v_band, false);
  if coalesce((v_quote->>'ok')::boolean, false) is not true then
    if coalesce(v_quote->>'error', '') = 'weight_required' then
      v_quote := public.batata_dpd_quote_shipping(v_modality, 2.0, '0_3', false);
    end if;
  end if;

  if coalesce((v_quote->>'ok')::boolean, false) is not true then
    raise exception '%', coalesce(v_quote->>'message', v_quote->>'error', 'invalid_shipping')
      using errcode = '22023';
  end if;

  v_cents := round((coalesce(v_quote->>'price_eur', '0'))::numeric * 100)::int;
  if v_cents < 0 then
    raise exception 'invalid_shipping_amount' using errcode = '22023';
  end if;
  return v_cents;
end;
$function$;

comment on function public.batata_commerce_quote_shipping_cents(text, jsonb, jsonb) is
  'ZIP216 C8-213-N01/N03: peso do catálogo; pickup exige PUDO; sem spoof cliente';

-- ---------------------------------------------------------------------------
-- C211-F-004 / C9-F-001: purchased só via engine/service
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
begin
  v_internal :=
    coalesce(current_setting('batata.allow_internal_order_cols', true), '') = '1'
    or coalesce(current_setting('batata.commerce_engine', true), '') = '1'
    or coalesce(current_setting('batata.commerce_confirm', true), '') = '1'
    or v_role = 'service_role';

  if v_uid is null or v_role is distinct from 'authenticated' then
    return NEW;
  end if;

  v_new_st := lower(trim(coalesce(NEW.status, '')));

  if TG_OP = 'INSERT' then
    if not v_internal then
      NEW.quote_fingerprint := null;
      NEW.pay_expires_at := null;
      NEW.articles_cents := null;
      NEW.shipping_cents := null;
      NEW.protection_cents := null;
      NEW.grand_total_cents := null;
      NEW.checkout_attempt_id := null;
      if v_new_st in ('purchased', 'paid', 'pago', 'accepted') then
        raise exception 'bundle_status_forbidden_on_insert' using errcode = '42501';
      end if;
      if v_new_st = '' or v_new_st is null then
        NEW.status := 'pending';
      end if;
    end if;
    return NEW;
  end if;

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
    NEW.quote_fingerprint := OLD.quote_fingerprint;
    NEW.pay_expires_at := OLD.pay_expires_at;
  elsif not v_internal then
    NEW.articles_cents := OLD.articles_cents;
    NEW.shipping_cents := OLD.shipping_cents;
    NEW.protection_cents := OLD.protection_cents;
    NEW.grand_total_cents := OLD.grand_total_cents;
    NEW.quote_fingerprint := OLD.quote_fingerprint;
    NEW.pay_expires_at := OLD.pay_expires_at;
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
    -- C211-F-004 / C9-F-001: purchased/paid só engine
    if v_new_st in ('purchased', 'paid', 'pago') and not v_internal then
      raise exception 'bundle_purchased_requires_payment_engine' using errcode = '42501';
    end if;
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
    if not v_internal then
      if not (
        (v_old_st = 'awaiting_payment' and v_new_st in ('pending', 'cancelled', 'expired'))
        or (v_old_st = 'pending' and v_new_st in ('awaiting_payment', 'cancelled', 'expired'))
        or (v_new_st in ('cancelled', 'expired'))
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
  end if;

  return NEW;
end;
$function$;

comment on function public.batata_product_bundles_guard_write() is
  'ZIP216 C211-F-004/C9-F-001: purchased só commerce_engine/service_role';

notify pgrst, 'reload schema';
