-- C1 ZIP 242 / P0-B (RT-P0-01)
-- Restore catalog coercion on product_bundles INSERT (regressed in 209/216).
-- Confirm-quote derives articles_cents from catalog − authorized discount (not hostile total_eur).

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

  v_new_st := lower(trim(coalesce(NEW.status, '')));

  if TG_OP = 'INSERT' then
    if not v_internal then
      -- Party + status
      if NEW.seller_id is not null and NEW.seller_id = v_uid then
        NEW.seller_id := v_uid;
        if NEW.buyer_id is null or NEW.buyer_id = v_uid then
          raise exception 'bundle_invalid_buyer' using errcode = '23514';
        end if;
      elsif NEW.buyer_id is null or NEW.buyer_id = v_uid then
        NEW.buyer_id := v_uid;
        if NEW.seller_id is null or NEW.seller_id = v_uid then
          raise exception 'bundle_invalid_seller' using errcode = '23514';
        end if;
        NEW.discount_pct := 0;
      else
        raise exception 'bundle_party_mismatch' using errcode = '42501';
      end if;

      if NEW.buyer_id = NEW.seller_id then
        raise exception 'bundle_same_party' using errcode = '23514';
      end if;
      if NEW.product_ids is null or coalesce(array_length(NEW.product_ids, 1), 0) < 1 then
        raise exception 'bundle_products_required' using errcode = '23514';
      end if;

      select count(*)::int into v_bad
      from unnest(NEW.product_ids) as pid
      where not exists (
        select 1 from public.products p
        where p.id = pid and p.seller_id = NEW.seller_id
      );
      if v_bad > 0 then
        raise exception 'bundle_product_seller_mismatch' using errcode = '23514';
      end if;

      select count(*)::int into v_dead
      from unnest(NEW.product_ids) as pid
      join public.products p on p.id = pid
      where coalesce(p.list_on_marketplace, false) = false
         or coalesce(p.is_sold, false) = true;
      if v_dead > 0 then
        raise exception 'bundle_product_not_listed' using errcode = '23514';
      end if;

      v_sub := public.batata_product_bundles_catalog_subtotal(NEW.product_ids);
      if coalesce(v_sub, 0) <= 0 then
        raise exception 'bundle_product_not_listed' using errcode = '23514';
      end if;
      v_pct := least(greatest(coalesce(NEW.discount_pct, 0), 0), 50);
      if v_uid is distinct from NEW.seller_id then
        v_pct := 0;
      end if;
      v_disc := round(v_sub * (v_pct / 100.0), 2);
      NEW.subtotal_eur := v_sub;
      NEW.discount_pct := v_pct;
      NEW.discount_eur := v_disc;
      NEW.total_eur := greatest(v_sub - v_disc, 0);

      NEW.quote_fingerprint := null;
      NEW.pay_expires_at := null;
      NEW.articles_cents := null;
      NEW.shipping_cents := null;
      NEW.protection_cents := null;
      NEW.grand_total_cents := null;
      NEW.checkout_attempt_id := null;
      if v_new_st in ('purchased', 'paid', 'pago', 'accepted', 'awaiting_payment') then
        raise exception 'bundle_status_forbidden_on_insert' using errcode = '42501';
      end if;
      NEW.status := 'pending';
      NEW.seller_confirm_expires_at := coalesce(
        NEW.seller_confirm_expires_at,
        timezone('utc', now()) + interval '48 hours'
      );
      NEW.rule_version := coalesce(NEW.rule_version, 'quote_before_pay_v1');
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
  'ZIP242: INSERT coerces total_eur from catalog; purchased só engine; buyer discount_pct=0';

-- Confirm quote: articles from catalog − seller discount (ignore hostile total_eur)
create or replace function public.batata_bundle_seller_confirm_quote(
  p_bundle_id uuid,
  p_weight_kg numeric,
  p_weight_band text default null,
  p_shipping_modality text default 'shop_to_shop',
  p_shipping_method text default 'Envio Transportadora (DPD)',
  p_delivery_point_ref text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_b public.product_bundles%rowtype;
  v_band text;
  v_modality text;
  v_ship_method text;
  v_articles_cents int;
  v_ship_cents int;
  v_prot_cents int;
  v_total int;
  v_fp text;
  v_lines jsonb := '[]'::jsonb;
  v_delivery jsonb;
  v_pid uuid;
  v_qty int;
  v_sub numeric;
  v_pct numeric(12, 2);
  v_disc numeric(12, 2);
  v_expected numeric(12, 2);
  v_dead int;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'auth_required');
  end if;
  if not public.batata_flag_enabled('bundle_quote_before_pay_v1') then
    return jsonb_build_object('ok', false, 'error', 'flag_disabled');
  end if;

  perform public.batata_bundle_touch_expiry(p_bundle_id);
  select * into v_b from public.product_bundles where id = p_bundle_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  if v_b.seller_id is distinct from v_uid and not coalesce(public.batata_is_admin(), false) then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;
  if v_b.status = 'expired' then
    return jsonb_build_object('ok', false, 'error', 'expired');
  end if;
  if v_b.status is distinct from 'pending' then
    return jsonb_build_object('ok', false, 'error', 'status_blocked', 'status', v_b.status);
  end if;

  select count(*)::int into v_dead
  from unnest(v_b.product_ids) pid
  join public.products p on p.id = pid
  where coalesce(p.is_sold, false) or not coalesce(p.list_on_marketplace, false);
  if v_dead > 0 then
    return jsonb_build_object('ok', false, 'error', 'article_unavailable');
  end if;

  v_band := nullif(trim(coalesce(p_weight_band, '')), '');
  if v_band is null and p_weight_kg is not null and p_weight_kg > 0 then
    v_band := public.batata_dpd_weight_band(p_weight_kg);
  end if;
  if v_band is null or v_band = 'over_10' then
    return jsonb_build_object('ok', false, 'error', 'weight_invalid');
  end if;

  v_modality := lower(trim(coalesce(p_shipping_modality, 'shop_to_shop')));
  if v_modality not in ('shop_to_shop', 'shop_to_home') then
    v_modality := 'shop_to_shop';
  end if;
  v_ship_method := coalesce(nullif(trim(p_shipping_method), ''), 'Envio Transportadora (DPD)');

  for v_pid, v_qty in
    select x.pid, count(*)::int from unnest(v_b.product_ids) x(pid) group by x.pid
  loop
    v_lines := v_lines || jsonb_build_array(jsonb_build_object(
      'product_id', v_pid, 'quantity', v_qty
    ));
  end loop;

  v_sub := public.batata_product_bundles_catalog_subtotal(v_b.product_ids);
  if coalesce(v_sub, 0) <= 0 then
    return jsonb_build_object('ok', false, 'error', 'article_unavailable');
  end if;
  v_pct := least(greatest(coalesce(v_b.discount_pct, 0), 0), 50);
  v_disc := round(v_sub * (v_pct / 100.0), 2);
  v_expected := greatest(v_sub - v_disc, 0);
  -- Fail-closed underpay: never seal articles from hostile total_eur below catalog.
  if coalesce(v_b.total_eur, 0) + 0.009 < v_expected then
    return jsonb_build_object(
      'ok', false,
      'error', 'bundle_total_below_catalog',
      'catalog_eur', v_expected,
      'row_total_eur', v_b.total_eur
    );
  end if;
  v_articles_cents := round(v_expected * 100)::int;

  v_delivery := jsonb_build_object(
    'shipping_modality', v_modality,
    'shipping_weight_band', v_band,
    'shipping_weight_kg', p_weight_kg,
    'use_delivery_weight', true,
    'seller_confirmed_weight', true,
    'delivery_point_ref', nullif(trim(coalesce(p_delivery_point_ref, '')), '')
  );
  v_ship_cents := public.batata_commerce_quote_shipping_cents(
    v_ship_method, v_lines, v_delivery
  );
  v_prot_cents := public.batata_commerce_protection_fee_cents(v_articles_cents, v_ship_cents);
  v_total := v_articles_cents + v_ship_cents + v_prot_cents;
  v_fp := public.batata_bundle_quote_fingerprint(v_b.product_ids);

  update public.product_bundles set
    status = 'awaiting_payment',
    responded_at = timezone('utc', now()),
    quoted_at = timezone('utc', now()),
    quote_shipping_method = v_ship_method,
    quote_shipping_modality = v_modality,
    quote_weight_kg = p_weight_kg,
    quote_weight_band = v_band,
    quote_delivery_point_ref = nullif(trim(coalesce(p_delivery_point_ref, '')), ''),
    subtotal_eur = v_sub,
    discount_pct = v_pct,
    discount_eur = v_disc,
    total_eur = v_expected,
    articles_cents = v_articles_cents,
    shipping_cents = v_ship_cents,
    protection_cents = v_prot_cents,
    grand_total_cents = v_total,
    quote_fingerprint = v_fp,
    quote_invalidated_at = null,
    quote_invalidation_reason = null,
    rule_version = 'quote_before_pay_v1',
    pay_expires_at = case
      when public.batata_flag_enabled('bundle_awaiting_payment_deadline_enabled')
        then timezone('utc', now()) + interval '24 hours'
      else null
    end
  where id = p_bundle_id;

  begin
    perform public.batata_emit_user_notification_trusted(
      v_b.buyer_id,
      'bundle_quote_ready',
      'Preço final do conjunto',
      format(
        'Artigos %s € + portes %s € + Proteção %s € = %s €. Podes pagar ou desistir.',
        to_char(v_articles_cents / 100.0, 'FM999990.00'),
        to_char(v_ship_cents / 100.0, 'FM999990.00'),
        to_char(v_prot_cents / 100.0, 'FM999990.00'),
        to_char(v_total / 100.0, 'FM999990.00')
      ),
      v_b.chat_id, null, null, v_uid,
      'bundle_quote_ready:' || p_bundle_id::text
    );
  exception when others then
    null;
  end;

  return jsonb_build_object(
    'ok', true,
    'bundle_id', p_bundle_id,
    'status', 'awaiting_payment',
    'articles_cents', v_articles_cents,
    'shipping_cents', v_ship_cents,
    'protection_cents', v_prot_cents,
    'grand_total_cents', v_total,
    'quote_weight_band', v_band,
    'quote_shipping_modality', v_modality,
    'pay_expires_at', (
      select pay_expires_at from public.product_bundles where id = p_bundle_id
    ),
    'stock_held', false,
    'c2_email_kind', 'bundle_quote_ready'
  );
end;
$$;

revoke all on function public.batata_bundle_seller_confirm_quote(uuid, numeric, text, text, text, text)
  from public, anon;
grant execute on function public.batata_bundle_seller_confirm_quote(uuid, numeric, text, text, text, text)
  to authenticated, service_role;

notify pgrst, 'reload schema';
