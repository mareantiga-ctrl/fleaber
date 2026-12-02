CREATE OR REPLACE FUNCTION public.batata_clawback_seller_release_for_dispute(p_order_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_order public.orders%rowtype;
  v_amt numeric := 0;
  v_role text := coalesce(auth.role(), '');
  v_uid uuid := auth.uid();
  v_has_open_dispute boolean := false;
  v_dispute_engine boolean :=
    coalesce(current_setting('batata.dispute_engine', true), '') = '1';
begin
  if p_order_id is null then
    return false;
  end if;

  -- RPC directa: apenas service_role (EXECUTE revogado a anon/authenticated).
  -- Trigger de disputa define batata.dispute_engine=1 (BEFORE INSERT — a linha
  -- ainda não existe; não exigir EXISTS aqui nesse caminho).
  if v_role is distinct from 'service_role' and not v_dispute_engine then
    raise exception 'clawback_forbidden' using errcode = '42501';
  end if;

  if v_role = 'service_role' and not v_dispute_engine then
    select exists (
      select 1
      from public.order_disputes d
      where d.order_id = p_order_id
        and lower(trim(coalesce(d.status, ''))) is distinct from 'recusada'
        and lower(trim(coalesce(d.status, ''))) is distinct from 'resolvida'
        and lower(trim(coalesce(d.status, ''))) is distinct from 'fechada'
    ) into v_has_open_dispute;
    if not v_has_open_dispute then
      raise exception 'clawback_requires_open_dispute' using errcode = '42501';
    end if;
  end if;

  perform set_config('batata.wallet_internal', '1', true);
  perform pg_advisory_xact_lock(
    ('x' || substr(md5(p_order_id::text), 1, 16))::bit(64)::bigint
  );

  select * into v_order from public.orders where id = p_order_id for update;
  if v_order.id is null or v_order.wallet_release_processed_at is null then
    return false;
  end if;

  select coalesce(sum(amount), 0) into v_amt
  from public.wallet_transactions
  where order_id = p_order_id
    and type = 'venda'
    and amount > 0;

  if v_amt <= 0 then
    return false;
  end if;

  if exists (
    select 1 from public.wallet_transactions
    where order_id = p_order_id
      and type = 'estorno'
      and amount >= v_amt
  ) then
    return false;
  end if;

  insert into public.wallet_transactions (
    wallet_id, order_id, amount, type, description
  ) values (
    v_order.seller_id,
    p_order_id,
    v_amt,
    'estorno',
    'Clawback: disputa aberta após libertação'
  );

  update public.wallets
     set balance = round(balance - v_amt, 2)
   where id = v_order.seller_id;

  perform set_config('batata.allow_internal_order_cols', '1', true);
  update public.orders
     set wallet_release_processed_at = null
   where id = p_order_id;

  return true;
end;
$function$
