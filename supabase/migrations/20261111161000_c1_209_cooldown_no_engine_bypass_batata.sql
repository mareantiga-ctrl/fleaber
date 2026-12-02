-- ZIP 209.1 — C7-F-011: cooldown NÃO pode bypass via batata.commerce_engine
-- O RPC de reserva/cancel define commerce_engine=1; o bypass anterior tornava o
-- cooldown inerte no único caminho que cria guaranteed+accepted.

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
      -- Apenas service_role (admin/repair). JWT + commerce_engine NÃO bypass.
      if v_role is distinct from 'service_role' then
        raise exception 'buyer_cancel_cooldown' using errcode = 'P0001';
      end if;
    end if;
  end if;
  return NEW;
end;
$function$;

comment on function public.batata_lrr_guard_cancel_cooldown() is
  'ZIP209.1 C7-F-011: cooldown aplica-se mesmo com batata.commerce_engine; só service_role bypass';

notify pgrst, 'reload schema';
