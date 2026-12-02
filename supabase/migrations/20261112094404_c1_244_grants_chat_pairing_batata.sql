-- C1 ZIP 244 / P3 A-18 + P3 F-027 (+ order_paid notify if settle path silent)
-- 1) REVOKE EXECUTE anon on batata_ps_create_pairing (keep authenticated/service).
-- 2) BEFORE UPDATE: restore chats.last_message unless service_role / commerce_engine
--    / SECURITY DEFINER writer (current_user not JWT role) — JWT participants cannot spoof.
-- 3) AFTER UPDATE status→pago|premio_rifa: emit order_paid_buyer/seller via trusted
--    (dedupe matches stripe-webhook so dual path does not double-notify).

-- ---------------------------------------------------------------------------
-- 1) Pairing grants (A-18)
-- ---------------------------------------------------------------------------
revoke all on function public.batata_ps_create_pairing(uuid, text)
  from public, anon;
grant execute on function public.batata_ps_create_pairing(uuid, text)
  to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2) chats.last_message server-only for JWT (F-027)
-- SECURITY INVOKER so current_user reflects the UPDATE executor:
--   JWT PostgREST → authenticated → restore OLD
--   SECURITY DEFINER RPC (DM emit, etc.) → owner → allow
--   service_role / batata.commerce_engine=1 → allow
-- ---------------------------------------------------------------------------
create or replace function public.batata_chats_guard_last_message_server_only()
returns trigger
language plpgsql
security invoker
set search_path to 'public'
as $function$
declare
  v_allow boolean := false;
begin
  if tg_op <> 'UPDATE' then
    return NEW;
  end if;

  if NEW.last_message is not distinct from OLD.last_message
     and NEW.last_message_time is not distinct from OLD.last_message_time then
    return NEW;
  end if;

  v_allow :=
    coalesce(auth.role(), '') = 'service_role'
    or coalesce(current_setting('batata.commerce_engine', true), '') = '1'
    -- SECURITY DEFINER writers run UPDATE as function owner, not JWT role
    or current_user::text not in ('authenticated', 'anon');

  if v_allow then
    return NEW;
  end if;

  -- JWT participant: ignore spoofed preview / time
  NEW.last_message := OLD.last_message;
  NEW.last_message_time := OLD.last_message_time;
  return NEW;
end;
$function$;

drop trigger if exists trg_batata_chats_guard_last_message_server_only on public.chats;
create trigger trg_batata_chats_guard_last_message_server_only
  before update on public.chats
  for each row
  execute function public.batata_chats_guard_last_message_server_only();

comment on function public.batata_chats_guard_last_message_server_only() is
  'ZIP244 F-027: JWT cannot spoof chats.last_message; service_role/commerce_engine/DEFINER ok';

-- ---------------------------------------------------------------------------
-- 3) order_paid notify on status→pago (covers CPI settle; dedupe vs webhook)
-- ---------------------------------------------------------------------------
create or replace function public.batata_orders_notify_order_paid()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_new text := lower(trim(coalesce(NEW.status, '')));
  v_old text := lower(trim(coalesce(OLD.status, '')));
begin
  if tg_op <> 'UPDATE' then
    return NEW;
  end if;
  if v_new not in ('pago', 'premio_rifa') then
    return NEW;
  end if;
  if v_old in ('pago', 'premio_rifa', 'enviado', 'entregue', 'concluido') then
    return NEW;
  end if;

  begin
    if NEW.buyer_id is not null then
      perform public.batata_emit_user_notification_trusted(
        NEW.buyer_id,
        'order_paid_buyer',
        'Já está! A tua compra na Fleaber foi confirmada',
        'O pagamento da tua compra foi confirmado.',
        null,
        NEW.product_id,
        null,
        NEW.seller_id,
        'order_paid:' || NEW.id::text || ':buyer'
      );
    end if;
    if NEW.seller_id is not null then
      perform public.batata_emit_user_notification_trusted(
        NEW.seller_id,
        'order_paid_seller',
        'Parabéns! Fizeste uma venda na Fleaber!',
        'Parabéns — o pagamento desta venda já está confirmado.',
        null,
        NEW.product_id,
        null,
        NEW.buyer_id,
        'order_paid:' || NEW.id::text || ':seller'
      );
    end if;
  exception when others then
    null;
  end;

  return NEW;
end;
$function$;

drop trigger if exists trg_batata_orders_notify_order_paid on public.orders;
create trigger trg_batata_orders_notify_order_paid
  after update of status on public.orders
  for each row
  execute function public.batata_orders_notify_order_paid();

comment on function public.batata_orders_notify_order_paid() is
  'ZIP244: emit order_paid_buyer/seller on status→pago; dedupe order_paid:uuid:role';

notify pgrst, 'reload schema';
