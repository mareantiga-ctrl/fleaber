-- C1 mission · C10-234-F-006
-- Notify buyer + seller when a reservation/pending-payment order is created.

create or replace function public.batata_orders_notify_reservation_created()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_status text := lower(trim(coalesce(NEW.status, '')));
begin
  if tg_op <> 'INSERT' then
    return NEW;
  end if;
  if v_status not in (
    'reserva_pendente', 'pendente', 'aguarda_pagamento',
    'aguarda_confirmacao', 'reservado'
  ) then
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
after insert on public.orders
for each row
execute function public.batata_orders_notify_reservation_created();
