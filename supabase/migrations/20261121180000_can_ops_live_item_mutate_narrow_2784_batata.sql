-- Mission 278.4 — S1-008
-- Narrow batata_can_ops_live_item: seller/staff/service/GUC only (no buyer).
-- Buyer DEFINER RPCs set batata.allow_internal_live_ops=1 before nested recompact/recompute.
-- BATATA: do not revoke bag_remove/cancel/reserve from authenticated.

create or replace function public.batata_can_ops_live_item(p_live_item_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_seller uuid;
  v_internal text;
begin
  begin
    v_internal := current_setting('batata.allow_internal_live_ops', true);
  exception
    when others then
      v_internal := '';
  end;
  if coalesce(v_internal, '') = '1' then
    return true;
  end if;

  if v_role = 'service_role' then
    return true;
  end if;
  if v_uid is null or p_live_item_id is null then
    return false;
  end if;

  select coalesce(l.seller_id, l.vendedor_id)
    into v_seller
  from public.live_items li
  join public.lives l on l.id = li.live_id
  where li.id = p_live_item_id;

  if v_seller is null then
    return false;
  end if;

  if v_seller = v_uid then
    return true;
  end if;

  if public.batata_staff_has_permission(v_seller, 'can_manage_reservations') then
    return true;
  end if;

  return false;
end;
$$;

comment on function public.batata_can_ops_live_item(uuid) is
  '278.4 mutate ops: seller/staff/service_role/GUC only. Buyers use bag_remove/cancel/reserve DEFINER with internal GUC.';

-- NOTE: bag_remove / cancel_guaranteed / reserve_with_policy bodies patched on PROD in 278.4
-- with perform set_config('batata.allow_internal_live_ops','1',true) at BEGIN.
-- Re-apply via tool/reports/mission-278.4/frente_a/apply_can_ops_split_2784.py if redeploying from scratch.
