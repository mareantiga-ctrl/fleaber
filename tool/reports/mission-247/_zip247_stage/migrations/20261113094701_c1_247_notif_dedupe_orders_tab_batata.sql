-- C1 ZIP 247 / A3 — harden reservation notify dedupe.
-- Unique index on dedupe_key already exists; UPDATE into pending must reuse
-- the same reservation_buyer/seller:<order_id> keys (idempotent).

create or replace function public.batata_orders_notify_reservation_created()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_status text := lower(trim(coalesce(NEW.status, '')));
  v_old text;
  v_should boolean := false;
begin
  if tg_op = 'INSERT' then
    v_should := v_status in (
      'reserva_pendente', 'pendente', 'aguarda_pagamento',
      'aguarda_confirmacao', 'reservado'
    );
  elsif tg_op = 'UPDATE' then
    v_old := lower(trim(coalesce(OLD.status, '')));
    v_should := v_status in (
      'reserva_pendente', 'pendente', 'aguarda_pagamento',
      'aguarda_confirmacao', 'reservado'
    ) and v_old is distinct from v_status
      and v_old not in (
        'reserva_pendente', 'pendente', 'aguarda_pagamento',
        'aguarda_confirmacao', 'reservado'
      );
  else
    return NEW;
  end if;

  if not v_should then
    return NEW;
  end if;

  if NEW.buyer_id is not null then
    perform public.batata_emit_user_notification_trusted(
      NEW.buyer_id,
      'reservation_pending_buyer',
      'Reserva a aguardar pagamento',
      'Tens uma encomenda pendente. Abre Encomendas e Compras para pagar ou cancelar.',
      null,
      NEW.product_id,
      null,
      NEW.seller_id,
      'reservation_buyer:' || NEW.id::text
    );
  end if;

  if NEW.seller_id is not null then
    perform public.batata_emit_user_notification_trusted(
      NEW.seller_id,
      'reservation_pending_seller',
      'Nova reserva pendente',
      'Um comprador reservou um artigo. O pagamento ainda não foi confirmado.',
      null,
      NEW.product_id,
      null,
      NEW.buyer_id,
      'reservation_seller:' || NEW.id::text
    );
  end if;

  return NEW;
end;
$function$;

drop trigger if exists trg_batata_orders_notify_reservation on public.orders;
create trigger trg_batata_orders_notify_reservation
after insert or update of status on public.orders
for each row
execute function public.batata_orders_notify_reservation_created();

comment on function public.batata_orders_notify_reservation_created() is
  'ZIP247: notify pending-payment once per order (dedupe reservation_buyer/seller:<id>).';
