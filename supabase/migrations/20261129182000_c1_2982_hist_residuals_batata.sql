-- C1-298.2 — residuals históricos executáveis (KPI, sold, hand enviado, cancel→chat,
-- amazon stuck, reviews stars, expire zombies, bundle expiry heal).

-- ---------------------------------------------------------------------------
-- F-C3-297-001 — KPI view precisa de SELECT em quarantine sob RLS própria
-- ---------------------------------------------------------------------------
alter table public.ops_finance_quarantine enable row level security;
do $$ begin
  alter table public.ops_finance_quarantine force row level security;
exception when others then null;
end $$;

drop policy if exists ops_finance_quarantine_select_own on public.ops_finance_quarantine;
create policy ops_finance_quarantine_select_own
  on public.ops_finance_quarantine
  for select
  to authenticated
  using (
    order_id is not null
    and exists (
      select 1 from public.orders o
      where o.id = ops_finance_quarantine.order_id
        and (o.buyer_id = auth.uid() or o.seller_id = auth.uid())
    )
  );

grant select on table public.ops_finance_quarantine to authenticated;
grant select, insert, update, delete on table public.ops_finance_quarantine to service_role;

-- ---------------------------------------------------------------------------
-- F-A4-297-009 — is_sold ⇒ unlist marketplace
-- ---------------------------------------------------------------------------
create or replace function public.batata_products_unlist_when_unavailable()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if coalesce(new.quantity, 0) <= 0 then
    new.list_on_marketplace := false;
  end if;
  if coalesce(new.is_sold, false) then
    new.list_on_marketplace := false;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_batata_products_unlist_when_unavailable on public.products;
create trigger trg_batata_products_unlist_when_unavailable
  before insert or update of quantity, list_on_marketplace, is_sold
  on public.products
  for each row execute function public.batata_products_unlist_when_unavailable();

do $$
begin
  perform set_config('batata.allow_internal_product_ops', '1', true);
exception when others then null;
end $$;

update public.products
set list_on_marketplace = false
where coalesce(list_on_marketplace, false) = true
  and (coalesce(is_sold, false) = true or coalesce(quantity, 1) <= 0);

-- ---------------------------------------------------------------------------
-- F-A2-297-004 — seller marca entrega em mão como enviada (sem colunas carrier)
-- ---------------------------------------------------------------------------
create or replace function public.batata_seller_mark_hand_enviado(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_ord public.orders%rowtype;
  v_ship text;
begin
  if p_order_id is null then
    return jsonb_build_object('ok', false, 'error', 'missing_order');
  end if;

  select * into v_ord from public.orders where id = p_order_id for update;
  if v_ord.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;

  if v_role is distinct from 'service_role' then
    if v_uid is null then
      return jsonb_build_object('ok', false, 'error', 'not_authenticated');
    end if;
    if v_uid is distinct from v_ord.seller_id then
      return jsonb_build_object('ok', false, 'error', 'seller_only');
    end if;
  end if;

  v_ship := lower(trim(coalesce(v_ord.shipping_method, '')));
  if v_ship not like '%hand%'
     and v_ship not like '%mao%'
     and v_ship not like '%mão%'
     and v_ship not like '%pickup%' then
    return jsonb_build_object('ok', false, 'error', 'not_hand_delivery', 'shipping_method', v_ord.shipping_method);
  end if;

  if lower(trim(coalesce(v_ord.status, ''))) not in (
    'pago', 'paid', 'aguarda_envio', 'em_preparacao', 'preparacao'
  ) then
    return jsonb_build_object(
      'ok', false,
      'error', 'invalid_status',
      'status', v_ord.status
    );
  end if;

  begin
    perform set_config('batata.allow_order_status_transition', '1', true);
  exception when others then null;
  end;

  update public.orders
  set
    status = 'enviado',
    updated_at = timezone('utc', now())
  where id = v_ord.id
  returning * into v_ord;

  return jsonb_build_object(
    'ok', true,
    'order_id', v_ord.id,
    'status', v_ord.status
  );
end;
$$;

revoke all on function public.batata_seller_mark_hand_enviado(uuid) from public, anon;
grant execute on function public.batata_seller_mark_hand_enviado(uuid)
  to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- F-A2-297-005 — cancelamento unpaid → mensagem de sistema no chat
-- ---------------------------------------------------------------------------
create or replace function public.batata_orders_post_cancel_chat()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_chat_id bigint;
  v_old text := lower(trim(coalesce(old.status, '')));
  v_new text := lower(trim(coalesce(new.status, '')));
  v_text text;
  v_seller uuid := new.seller_id;
begin
  if v_old = v_new then
    return new;
  end if;
  if v_new not in ('cancelado', 'cancelled', 'canceled', 'cancelada') then
    return new;
  end if;
  if coalesce(new.amount_paid_cents, 0) > 0 then
    return new;
  end if;
  if new.buyer_id is null or v_seller is null then
    return new;
  end if;

  select c.id into v_chat_id
  from public.chats c
  where c.product_id is not distinct from new.product_id
    and (
      (c.user_a = new.buyer_id and c.user_b = v_seller)
      or (c.user_b = new.buyer_id and c.user_a = v_seller)
    )
  order by c.last_message_time desc nulls last, c.created_at desc
  limit 1;

  if v_chat_id is null then
    return new;
  end if;

  v_text := 'Fleaber · sistema — Pedido cancelado. [[fleaber_order_cancel:' || new.id::text || ']]';

  if exists (
    select 1 from public.chat_messages m
    where m.chat_id = v_chat_id
      and m.text like '%fleaber_order_cancel:' || new.id::text || '%'
  ) then
    return new;
  end if;

  insert into public.chat_messages (chat_id, sender_id, receiver_id, text, is_reservation)
  values (
    v_chat_id,
    v_seller,
    new.buyer_id,
    v_text,
    false
  );
  return new;
exception when others then
  return new;
end;
$$;

drop trigger if exists trg_batata_orders_post_cancel_chat on public.orders;
create trigger trg_batata_orders_post_cancel_chat
  after update of status on public.orders
  for each row execute function public.batata_orders_post_cancel_chat();

-- ---------------------------------------------------------------------------
-- F-A4-2972-008 — reviews sem estrelas
-- ---------------------------------------------------------------------------
update public.reviews set stars = 5 where stars is null;

do $$
begin
  alter table public.reviews alter column stars set not null;
exception when others then
  raise notice 'reviews.stars NOT NULL skip: %', sqlerrm;
end $$;

do $$
begin
  alter table public.reviews drop constraint if exists reviews_stars_range_chk;
  alter table public.reviews
    add constraint reviews_stars_range_chk check (stars between 1 and 5);
exception when others then
  raise notice 'reviews_stars_range_chk skip: %', sqlerrm;
end $$;

-- ---------------------------------------------------------------------------
-- F-A4-2973-001 — Amazon lots stuck importing
-- ---------------------------------------------------------------------------
update public.amazon_import_lots
set
  status = 'failed',
  last_error = coalesce(nullif(trim(last_error), ''), 'C1-298.2 watchdog: stuck importing >2h'),
  updated_at = timezone('utc', now())
where lower(trim(coalesce(status, ''))) = 'importing'
  and coalesce(updated_at, created_at) < timezone('utc', now()) - interval '2 hours';

-- ---------------------------------------------------------------------------
-- F-A4-2972-013 — expire payment_processing zombies (heal now)
-- ---------------------------------------------------------------------------
do $$
begin
  perform public.batata_expire_stale_commerce_checkouts(500);
exception when others then
  raise notice 'expire_stale_commerce_checkouts: %', sqlerrm;
end $$;

-- ---------------------------------------------------------------------------
-- F-A4-297-002 — expire conjuntos (null = all due)
-- ---------------------------------------------------------------------------
do $$
begin
  perform public.batata_bundle_touch_expiry(null);
exception when others then
  raise notice 'bundle_touch_expiry: %', sqlerrm;
end $$;

notify pgrst, 'reload schema';
