-- C1 ZIP 203 / C7-F-003 — congelar articles_cents / shipping_cents / protection_cents /
-- grand_total_cents após cotação; JWT não altera montantes de pagamento.

create or replace function public.batata_product_bundles_guard_write()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_bad int := 0;
  v_dead int := 0;
  v_new_st text;
  v_old_st text;
  v_sub numeric(12, 2);
  v_pct numeric(5, 2);
  v_disc numeric(12, 2);
  v_quoted boolean := false;
begin
  if v_role is distinct from 'authenticated' or v_uid is null then
    return NEW;
  end if;

  if TG_OP = 'INSERT' then
    if NEW.seller_id is not null and NEW.seller_id = v_uid then
      NEW.seller_id := v_uid;
      if NEW.buyer_id is null or NEW.buyer_id = v_uid then
        raise exception 'bundle_invalid_buyer' using errcode = '23514';
      end if;
      if lower(trim(coalesce(NEW.status, 'pending'))) is distinct from 'pending' then
        raise exception 'bundle_status_pending_only' using errcode = '23514';
      end if;
      NEW.status := 'pending';
    elsif NEW.buyer_id is null or NEW.buyer_id = v_uid then
      NEW.buyer_id := v_uid;
      if NEW.seller_id is null or NEW.seller_id = v_uid then
        raise exception 'bundle_invalid_seller' using errcode = '23514';
      end if;
      if lower(trim(coalesce(NEW.status, 'pending'))) is distinct from 'pending' then
        raise exception 'bundle_status_pending_only' using errcode = '23514';
      end if;
      NEW.status := 'pending';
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
    -- C7-F-003: insert nunca traz cents de pagamento selados
    NEW.articles_cents := null;
    NEW.shipping_cents := null;
    NEW.protection_cents := null;
    NEW.grand_total_cents := null;
    NEW.seller_confirm_expires_at := coalesce(
      NEW.seller_confirm_expires_at,
      timezone('utc', now()) + interval '48 hours'
    );
    NEW.rule_version := coalesce(NEW.rule_version, 'quote_before_pay_v1');
    return NEW;
  end if;

  NEW.buyer_id := OLD.buyer_id;
  NEW.seller_id := OLD.seller_id;
  NEW.product_ids := OLD.product_ids;

  v_new_st := lower(trim(coalesce(NEW.status, '')));
  v_old_st := lower(trim(coalesce(OLD.status, '')));

  -- C7-F-003: após cotação / estados pagos, JWT não mexe em *_cents
  v_quoted := v_old_st in (
    'awaiting_payment', 'accepted', 'purchased', 'paid', 'pago',
    'rejected', 'cancelled', 'cancelado', 'expired'
  ) or (
    OLD.grand_total_cents is not null
    or OLD.articles_cents is not null
  );

  if v_quoted then
    NEW.articles_cents := OLD.articles_cents;
    NEW.shipping_cents := OLD.shipping_cents;
    NEW.protection_cents := OLD.protection_cents;
    NEW.grand_total_cents := OLD.grand_total_cents;
  elsif v_uid is distinct from OLD.seller_id then
    -- buyer nunca escreve cents
    NEW.articles_cents := OLD.articles_cents;
    NEW.shipping_cents := OLD.shipping_cents;
    NEW.protection_cents := OLD.protection_cents;
    NEW.grand_total_cents := OLD.grand_total_cents;
  else
    -- seller em pending: ainda não selar cents via REST — só RPC confirm_quote
    NEW.articles_cents := OLD.articles_cents;
    NEW.shipping_cents := OLD.shipping_cents;
    NEW.protection_cents := OLD.protection_cents;
    NEW.grand_total_cents := OLD.grand_total_cents;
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
    end if;
  end if;

  return NEW;
end;
$fn$;

comment on function public.batata_product_bundles_guard_write() is
  'C7-F-003: freeze *_cents after quote; JWT cannot underpay bundles.';

notify pgrst, 'reload schema';
