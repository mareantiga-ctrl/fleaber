-- C1-308.1 / A1 — F-A1-308-01 / RT-A4-2931 residual PII na tabela crua live_messages
-- Problema: view Hub já mascara, mas WRITE path grava handle/nome no body (e sender_label).
-- Correcção (WRITE + backfill):
--   * batata_live_purchase_broadcast → «✅ Um comprador comprou …», sender_label=Sistema
--   * batata_live_announce_pending_reservation → «🛍️ Um comprador reservou …»
--   * batata_live_reservation_accept_broadcast → «… · Um comprador tem 5 dias para pagar»
--   * UPDATE histórico kind=system com o mesmo padrão da view
-- Seller panel continua a ver nomes via reservas (res-conv / _buyerNameLabel) — BATATA.
-- Higiene: REVOKE anon INSERT/UPDATE/DELETE em live_messages (F-A1-308-05).
-- Não altera: RLS select, chat/tip sender_label, view hub_live_messages_public.

BEGIN;

-- 1) Purchase FOMO — body público sem handle
CREATE OR REPLACE FUNCTION public.batata_live_purchase_broadcast(
  p_live_id uuid,
  p_buyer_id uuid,
  p_live_item_id uuid
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_seller uuid;
  v_ref text;
  v_title text;
  v_label text;
  v_body text;
  v_paid boolean := false;
begin
  if p_live_id is null or p_buyer_id is null or p_live_item_id is null then
    return false;
  end if;

  select coalesce(l.seller_id, l.vendedor_id)
  into v_seller
  from public.lives l
  where l.id = p_live_id;

  if v_seller is null then
    return false;
  end if;

  -- JWT: buyer próprio OU seller/staff — e sempre com order paga do item
  if v_role = 'authenticated' and v_uid is not null then
    if v_uid is distinct from p_buyer_id
       and v_uid is distinct from v_seller
       and not public.batata_staff_has_permission(v_seller, 'can_manage_chat') then
      return false;
    end if;
  end if;

  select exists (
    select 1
    from public.orders o
    where o.buyer_id = p_buyer_id
      and o.live_item_id = p_live_item_id
      and o.live_id is not distinct from p_live_id
      and (
        coalesce(o.amount_paid_cents, 0) > 0
        or coalesce(nullif(trim(o.stripe_payment_intent_id), ''), '') <> ''
      )
      and lower(trim(coalesce(o.status, ''))) in (
        'pago', 'enviado', 'entregue', 'concluido', 'premio_rifa'
      )
  ) into v_paid;

  if not coalesce(v_paid, false) then
    return false;
  end if;

  select coalesce(nullif(trim(ref_code), ''), ''),
         coalesce(nullif(trim(title), ''), '')
  into v_ref, v_title
  from public.live_items
  where id = p_live_item_id
  limit 1;

  if v_title <> '' then
    v_label := v_title;
  elsif v_ref <> '' then
    v_label := 'Ref ' || v_ref;
  else
    v_label := 'artigo';
  end if;

  -- C1-308.1: body público opaco; painel vendedor resolve nome via reservas.
  v_body := '✅ Um comprador comprou ' || v_label;

  if exists (
    select 1
    from public.live_messages m
    where m.live_id = p_live_id
      and m.kind = 'system'
      and m.user_id = p_buyer_id
      and m.body = v_body
      and m.created_at > now() - interval '15 minutes'
  ) then
    return true;
  end if;

  insert into public.live_messages (
    live_id,
    user_id,
    kind,
    body,
    sender_label
  ) values (
    p_live_id,
    p_buyer_id,
    'system',
    v_body,
    'Sistema'
  );

  return true;
end;
$function$;

REVOKE ALL ON FUNCTION public.batata_live_purchase_broadcast(uuid, uuid, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.batata_live_purchase_broadcast(uuid, uuid, uuid)
  TO authenticated, service_role;

-- 2) Pending reservation announce
CREATE OR REPLACE FUNCTION public.batata_live_announce_pending_reservation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  v_label text;
  v_body text;
  v_channel text := 'fleaber';
  v_user uuid;
begin
  if tg_op <> 'INSERT' then
    return new;
  end if;
  if lower(trim(coalesce(new.status, ''))) is distinct from 'pending' then
    return new;
  end if;
  if lower(trim(coalesce(new.ingest_status, ''))) = 'rejected' then
    return new;
  end if;
  if new.live_id is null or new.live_item_id is null then
    return new;
  end if;

  v_label := public.batata_live_item_chat_label(new.live_item_id);
  -- C1-308.1: sem nome no body público
  v_body := '🛍️ Um comprador reservou ' || v_label;

  if lower(trim(coalesce(new.source, ''))) = 'facebook_manual' then
    v_channel := 'fleaber';
  end if;

  v_user := coalesce(new.buyer_id, new.seller_id);

  if exists (
    select 1
    from public.live_messages m
    where m.live_id = new.live_id
      and m.body = v_body
      and m.created_at > now() - interval '45 seconds'
  ) then
    return new;
  end if;

  begin
    insert into public.live_messages (
      live_id, user_id, kind, body, sender_label, channel
    ) values (
      new.live_id, v_user, 'system', v_body, 'Sistema', v_channel
    );
  exception when others then
    null;
  end;

  return new;
end;
$function$;

-- 3) Accept broadcast — sem nome no body
CREATE OR REPLACE FUNCTION public.batata_live_reservation_accept_broadcast(
  p_live_id uuid,
  p_buyer_id uuid,
  p_live_item_id uuid,
  p_requested_qty integer DEFAULT 1
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_seller uuid;
  v_label text;
  v_body text;
  v_qty integer;
  v_has_accept boolean := false;
begin
  if p_live_id is null or p_live_item_id is null then
    return false;
  end if;

  select coalesce(seller_id, vendedor_id) into v_seller from public.lives where id = p_live_id;
  if v_seller is null then
    return false;
  end if;

  if v_role is distinct from 'service_role' then
    if v_uid is null or v_role is distinct from 'authenticated' then
      return false;
    end if;
    if v_uid is distinct from v_seller
       and not public.batata_staff_has_permission(v_seller, 'can_manage_chat')
       and not public.batata_staff_has_permission(v_seller, 'can_manage_reservations') then
      return false;
    end if;
  end if;

  select exists(
    select 1 from public.live_reservation_requests r
    where r.live_id = p_live_id
      and r.live_item_id = p_live_item_id
      and r.status = 'accepted'
      and (
        (p_buyer_id is not null and r.buyer_id = p_buyer_id)
        or (p_buyer_id is null and r.buyer_id is null)
      )
  ) into v_has_accept;
  if not coalesce(v_has_accept, false) then
    return false;
  end if;

  v_label := public.batata_live_item_chat_label(p_live_item_id);
  v_qty := greatest(coalesce(p_requested_qty, 1), 1);

  if v_qty > 1 then
    v_body := '🔒 Reserva aceite — ' || v_qty || ' un. · ' || v_label
      || ' · Um comprador tem 5 dias para pagar';
  else
    v_body := '🔒 Reserva aceite — ' || v_label || ' · Um comprador'
      || ' tem 5 dias para pagar';
  end if;

  if exists (
    select 1 from public.live_messages m
    where m.live_id = p_live_id and m.body = v_body
      and m.created_at > now() - interval '2 minutes'
  ) then
    return true;
  end if;

  insert into public.live_messages (live_id, user_id, kind, body, sender_label, channel)
  values (
    p_live_id,
    coalesce(p_buyer_id, v_seller),
    'system',
    v_body,
    'Sistema',
    'fleaber'
  );
  return true;
end;
$function$;

REVOKE ALL ON FUNCTION public.batata_live_reservation_accept_broadcast(uuid, uuid, uuid, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.batata_live_reservation_accept_broadcast(uuid, uuid, uuid, integer)
  TO authenticated, service_role;

-- 4) Backfill histórico (mesma máscara da view Hub)
UPDATE public.live_messages m
SET body = regexp_replace(
      regexp_replace(
        regexp_replace(
          m.body,
          '^(🛍️ |↩ |✅ |💳 )(.+?)( (pediu|reservou|cancelou|adicionou|comprou)\M)',
          E'\\1Um comprador\\3',
          'g'
        ),
        '^(Buyer|Comprador) (.+?)( (pediu|reservou|cancelou|adicionou|comprou)\M)',
        E'Um comprador\\3',
        'g'
      ),
      ' · [^·]+ tem 5 dias para pagar$',
      ' · Um comprador tem 5 dias para pagar'
    ),
    sender_label = case
      when coalesce(nullif(trim(m.sender_label), ''), '') in ('', 'Sistema') then m.sender_label
      when m.kind = 'system' then 'Sistema'
      else m.sender_label
    end
WHERE m.kind = 'system'
  AND (
    m.body ~ '^(🛍️ |↩ |✅ |💳 )(?!Um comprador)\S+'
    OR m.body ~ '^(Buyer|Comprador) '
    OR m.body ~ ' · [^·]+ tem 5 dias para pagar$'
  );

-- 5) Higiene grants anon (F-A1-308-05) — RLS já bloqueava; revogar privilegio residual
REVOKE INSERT, UPDATE, DELETE ON public.live_messages FROM anon;

NOTIFY pgrst, 'reload schema';

COMMIT;
