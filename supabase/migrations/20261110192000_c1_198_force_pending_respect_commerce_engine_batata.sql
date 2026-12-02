-- BATATA ZIP 198 — P0 0221
-- force_pending_manual was rewriting GUARANTEED/accepted inserts from
-- batata_reserve_with_policy (authenticated buyer JWT) back to pending.
-- available_qty_engine only counts status=accepted → oversell under concurrency.
-- Fix: honour batata.commerce_engine GUC; never demote guaranteed+accepted.

create or replace function public.batata_live_reservation_force_pending_manual()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $$
begin
  -- Commerce engine (reserve/accept/cancel RPCs) sets this GUC in-transaction.
  if coalesce(current_setting('batata.commerce_engine', true), '') = '1' then
    return NEW;
  end if;

  -- Guaranteed holds must stay accepted so qty engine blocks stock.
  if coalesce(NEW.request_kind, '') = 'guaranteed'
     and coalesce(NEW.status, '') = 'accepted' then
    return NEW;
  end if;

  if coalesce(auth.role(), '') = 'authenticated'
     and NEW.source in ('facebook_manual', 'helper_manual', 'fleaber_live')
     and public.batata_live_reservation_status_consumes_capacity(NEW.status) then
    NEW.status := 'pending';
  end if;
  return NEW;
end;
$$;

comment on function public.batata_live_reservation_force_pending_manual() is
  'Forces pending on client capacity-consuming inserts; skips commerce_engine GUC and guaranteed+accepted.';
