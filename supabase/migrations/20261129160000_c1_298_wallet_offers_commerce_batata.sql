-- C1-298 — Carteira no concluído + cartões oferta + higiene offers.
-- BATATA: não enfraquece RLS; release só em concluido + regras existentes.

begin;

-- =============================================================================
-- 1) net_disbursed: permitir engine (GUC) / service — sem abrir a JWT estranho
-- =============================================================================
CREATE OR REPLACE FUNCTION public.batata_order_wallet_net_disbursed_eur(p_order_id uuid)
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_role text := coalesce(auth.role(), '');
  v_uid uuid := auth.uid();
  v_buyer uuid;
  v_seller uuid;
  v_sum numeric := 0;
  v_internal boolean := coalesce(current_setting('batata.wallet_internal', true), '') = '1'
    or coalesce(current_setting('batata.allow_internal_order_cols', true), '') = '1';
begin
  if p_order_id is null then
    return 0::numeric(12, 2);
  end if;

  select buyer_id, seller_id into v_buyer, v_seller
  from public.orders where id = p_order_id;
  if not found then
    return 0::numeric(12, 2);
  end if;

  -- C1-298: service_role / admin / party / GUC interno (trigger release)
  if v_role is distinct from 'service_role'
     and not v_internal
     and v_uid is distinct from v_buyer
     and v_uid is distinct from v_seller
     and not coalesce(public.batata_is_admin(), false) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  select coalesce(sum(
    case
      when type in ('venda', 'reembolso') then amount
      when type = 'estorno' then -amount
      else 0
    end
  ), 0)
  into v_sum
  from public.wallet_transactions
  where order_id = p_order_id;

  return round(greatest(v_sum, 0), 2)::numeric(12, 2);
end;
$function$;

-- =============================================================================
-- 2) Trigger: ao passar a concluido → tentar libertar carteira (C2C imediato;
--    B2C respeita funds_hold_until dentro do RPC)
-- =============================================================================
CREATE OR REPLACE FUNCTION public.batata_orders_try_release_wallet_on_concluido()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if lower(coalesce(NEW.status, '')) = 'concluido'
     and lower(coalesce(OLD.status, '')) is distinct from 'concluido' then
    perform set_config('batata.wallet_internal', '1', true);
    perform set_config('batata.allow_internal_order_cols', '1', true);
    begin
      perform public.batata_release_seller_wallet_for_order(NEW.id);
    exception when others then
      -- Não reverter o concluido; cron/retry pode libertar depois.
      raise warning 'wallet_release_on_concluido failed order=% err=%', NEW.id, SQLERRM;
    end;
  end if;
  return NEW;
end;
$function$;

DROP TRIGGER IF EXISTS trg_batata_orders_release_wallet_on_concluido ON public.orders;
CREATE TRIGGER trg_batata_orders_release_wallet_on_concluido
  AFTER UPDATE OF status ON public.orders
  FOR EACH ROW
  EXECUTE FUNCTION public.batata_orders_try_release_wallet_on_concluido();

REVOKE ALL ON FUNCTION public.batata_orders_try_release_wallet_on_concluido() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.batata_orders_try_release_wallet_on_concluido() TO service_role;

-- =============================================================================
-- 3) Garantir cartão price_offer no chat (F-A3-2973-002)
-- =============================================================================
CREATE OR REPLACE FUNCTION public.batata_ensure_price_offer_chat_card(p_offer_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_offer public.product_offers%rowtype;
  v_text text;
  v_exists bigint;
  v_msg_id bigint;
begin
  if p_offer_id is null then
    return jsonb_build_object('ok', false, 'error', 'missing_offer');
  end if;
  select * into v_offer from public.product_offers where id = p_offer_id;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'offer_not_found');
  end if;
  if v_offer.chat_id is null then
    return jsonb_build_object('ok', false, 'error', 'offer_no_chat');
  end if;

  select cm.id into v_exists
  from public.chat_messages cm
  where cm.chat_id = v_offer.chat_id
    and cm.text like '%"kind":"price_offer"%'
    and cm.text like ('%' || v_offer.id::text || '%')
  order by cm.created_at asc
  limit 1;
  if v_exists is not null then
    return jsonb_build_object('ok', true, 'reused', true, 'message_id', v_exists);
  end if;

  v_text := 'FLEABER_JSON_V1:' || jsonb_build_object(
    'kind', 'price_offer',
    'offer_id', v_offer.id,
    'product_id', v_offer.product_id,
    'buyer_id', v_offer.buyer_id,
    'seller_id', v_offer.seller_id,
    'amount', v_offer.amount,
    'list_price', v_offer.list_price,
    'offered_by', v_offer.offered_by,
    'expires_at', v_offer.expires_at,
    'v', 1
  )::text;

  insert into public.chat_messages (
    sender_id, receiver_id, chat_id, text, is_read, is_reservation
  ) values (
    v_offer.buyer_id, v_offer.seller_id, v_offer.chat_id, v_text, false, false
  ) returning id into v_msg_id;

  update public.chats
  set last_message = 'Proposta: ' || coalesce(v_offer.amount::text, '?') || ' €',
      last_message_time = timezone('utc', now())
  where id = v_offer.chat_id;

  return jsonb_build_object('ok', true, 'reused', false, 'message_id', v_msg_id);
end;
$function$;

REVOKE ALL ON FUNCTION public.batata_ensure_price_offer_chat_card(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.batata_ensure_price_offer_chat_card(uuid)
  TO authenticated, service_role;

-- Backfill pending com chat e sem card
DO $$
declare
  r record;
begin
  for r in
    select po.id
    from public.product_offers po
    where po.status = 'pending'
      and po.chat_id is not null
      and not exists (
        select 1 from public.chat_messages m
        where m.chat_id = po.chat_id
          and m.text like '%"kind":"price_offer"%'
          and m.text like ('%' || po.id::text || '%')
      )
  loop
    perform public.batata_ensure_price_offer_chat_card(r.id);
  end loop;
end $$;

-- Trigger: após insert pending com chat_id → card
CREATE OR REPLACE FUNCTION public.batata_product_offers_ensure_chat_card_tg()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if NEW.chat_id is not null
     and lower(coalesce(NEW.status, '')) in ('pending', 'accepted') then
    begin
      perform public.batata_ensure_price_offer_chat_card(NEW.id);
    exception when others then
      raise warning 'offer_chat_card_failed offer=% err=%', NEW.id, SQLERRM;
    end;
  end if;
  return NEW;
end;
$function$;

DROP TRIGGER IF EXISTS trg_batata_product_offers_ensure_chat_card ON public.product_offers;
CREATE TRIGGER trg_batata_product_offers_ensure_chat_card
  AFTER INSERT OR UPDATE OF status, chat_id ON public.product_offers
  FOR EACH ROW
  EXECUTE FUNCTION public.batata_product_offers_ensure_chat_card_tg();

-- =============================================================================
-- 4) Expirar offers pending passadas (F-A4-2972-009) — RPC service + authenticated seller/buyer
-- =============================================================================
CREATE OR REPLACE FUNCTION public.batata_expire_stale_product_offers(p_limit int DEFAULT 200)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_n int := 0;
  v_role text := coalesce(auth.role(), '');
begin
  if v_role is distinct from 'service_role'
     and not coalesce(public.batata_is_admin(), false) then
    -- sellers/buyers: só as suas
    update public.product_offers po
    set status = 'expired',
        responded_at = coalesce(po.responded_at, timezone('utc', now()))
    where po.status = 'pending'
      and po.expires_at is not null
      and po.expires_at < timezone('utc', now())
      and (
        po.seller_id = auth.uid() or po.buyer_id = auth.uid()
      );
    get diagnostics v_n = row_count;
    return jsonb_build_object('ok', true, 'expired', v_n, 'scope', 'party');
  end if;

  update public.product_offers po
  set status = 'expired',
      responded_at = coalesce(po.responded_at, timezone('utc', now()))
  where po.id in (
    select id from public.product_offers
    where status = 'pending'
      and expires_at is not null
      and expires_at < timezone('utc', now())
    order by expires_at asc
    limit greatest(1, least(coalesce(p_limit, 200), 2000))
  );
  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', true, 'expired', v_n, 'scope', 'global');
end;
$function$;

REVOKE ALL ON FUNCTION public.batata_expire_stale_product_offers(int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.batata_expire_stale_product_offers(int)
  TO authenticated, service_role;

-- One-shot expire now
SELECT public.batata_expire_stale_product_offers(500);

-- Heal: tentar libertar concluídos sem release (C2C / hold expirado)
DO $$
declare
  r record;
  v_ok boolean;
begin
  for r in
    select id from public.orders
    where lower(status) = 'concluido'
      and wallet_release_processed_at is null
      and (funds_hold_until is null or funds_hold_until <= timezone('utc', now()))
    order by created_at asc nulls last
    limit 50
  loop
    begin
      perform set_config('batata.wallet_internal', '1', true);
      perform set_config('batata.allow_internal_order_cols', '1', true);
      v_ok := public.batata_release_seller_wallet_for_order(r.id);
    exception when others then
      raise warning 'heal_release failed % %', r.id, SQLERRM;
    end;
  end loop;
end $$;

commit;
