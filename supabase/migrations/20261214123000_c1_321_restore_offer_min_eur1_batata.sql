-- Mission 321 C1 / LM-00918 · LM-00913 — restore technical floor amount >= €1
-- on product_offers INSERT. Mission 300.1 had relaxed to amount > 0; E373
-- re-failed buyer REST underpay (€0.01). CHECK (amount >= 1) NOT VALID already
-- blocks new rows; align trigger for clear error + defense-in-depth.
-- Does NOT reintroduce the contested 40%-of-list rule from C1-300.

BEGIN;

CREATE OR REPLACE FUNCTION public.batata_product_offers_guard_authority()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  v_seller uuid;
  v_price numeric;
  v_vac boolean;
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
begin
  if v_role in ('service_role', 'supabase_admin') and v_uid is null then
    return new;
  end if;

  if tg_op = 'INSERT' then
    select p.seller_id, p.price, coalesce(pr.vacation_mode, false)
      into v_seller, v_price, v_vac
    from public.products p
    left join public.profiles pr on pr.id = p.seller_id
    where p.id = new.product_id;

    if v_seller is null then
      raise exception 'offer_product_missing' using errcode = 'P0001';
    end if;

    new.seller_id := v_seller;
    new.status := 'pending';
    new.responded_at := null;
    if v_uid is not null then
      if new.offered_by is null or new.offered_by not in ('buyer', 'seller') then
        new.offered_by := 'buyer';
      end if;
      if new.offered_by = 'buyer' then
        new.buyer_id := v_uid;
      end if;
    end if;
    if new.list_price is null then
      new.list_price := v_price;
    end if;
    if new.buyer_id is not null and new.buyer_id = new.seller_id then
      raise exception 'offer_buyer_is_seller' using errcode = 'P0001';
    end if;
    if v_vac then
      raise exception 'seller_on_vacation' using errcode = 'P0001';
    end if;
    -- E373 / LM-00918: technical floor €1 (not 40% list). Cap 100000.
    if new.amount is null
       or new.amount < 1
       or new.amount > coalesce(v_price, new.list_price, new.amount)
       or new.amount > 100000 then
      raise exception 'invalid_offer_amount' using errcode = 'P0001';
    end if;
    return new;
  end if;

  if tg_op = 'UPDATE' then
    if new.product_id is distinct from old.product_id
       or new.buyer_id is distinct from old.buyer_id
       or new.seller_id is distinct from old.seller_id
       or new.offered_by is distinct from old.offered_by then
      raise exception 'offer_fields_immutable' using errcode = '42501';
    end if;
    if new.amount is distinct from old.amount then
      raise exception 'offer_amount_immutable' using errcode = '42501';
    end if;
    if lower(coalesce(old.status, '')) in (
      'accepted', 'rejected', 'expired', 'cancelled', 'superseded'
    ) then
      if new.status is distinct from old.status
         or new.responded_at is distinct from old.responded_at
         or new.amount is distinct from old.amount then
        raise exception 'offer_terminal_frozen' using errcode = '42501';
      end if;
      return new;
    end if;
    if lower(coalesce(new.status, '')) = 'accepted'
       and lower(coalesce(old.status, '')) is distinct from 'accepted' then
      if coalesce(old.offered_by, 'buyer') = 'buyer' then
        if v_uid is null or v_uid is distinct from old.seller_id then
          raise exception 'offer_accept_not_authorized' using errcode = '42501';
        end if;
      else
        if v_uid is null or v_uid is distinct from old.buyer_id then
          raise exception 'offer_accept_not_authorized' using errcode = '42501';
        end if;
      end if;
      new.responded_at := coalesce(new.responded_at, timezone('utc', now()));
    end if;
  end if;
  return new;
end;
$function$;

COMMIT;
