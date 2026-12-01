CREATE OR REPLACE FUNCTION public.batata_wallet_apply_tip_once(p_wallet_id uuid, p_tip_id uuid, p_amount numeric, p_type text, p_description text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_row_count integer := 0;
  v_tip public.live_tips%rowtype;
  v_amt numeric(12, 2);
  v_role text := coalesce(auth.role(), '');
  v_type text := lower(trim(coalesce(p_type, '')));
begin
  if p_wallet_id is null or p_tip_id is null then
    return false;
  end if;

  v_amt := round(coalesce(p_amount, 0), 2);
  if v_amt = 0 then
    return false;
  end if;

  select * into v_tip
  from public.live_tips t
  where t.id = p_tip_id
  for update;
  if not found then
    return false;
  end if;

  -- Pending Stripe só via service_role (settle Edge). JWT não minta em tip pending.
  if lower(trim(coalesce(v_tip.status, ''))) = 'pending'
     and lower(trim(coalesce(v_tip.payment_source, ''))) = 'stripe'
     and v_role is distinct from 'service_role' then
    raise exception 'tip_pending_stripe_service_only' using errcode = '42501';
  end if;

  if v_amt > 0 then
    if p_wallet_id is distinct from v_tip.seller_id then
      raise exception 'tip_credit_wallet_mismatch' using errcode = '42501';
    end if;
    if v_amt is distinct from round(coalesce(v_tip.seller_amount, 0), 2) then
      raise exception 'tip_credit_amount_mismatch' using errcode = '23514';
    end if;
    if v_type is distinct from 'gorjeta_recebida' then
      raise exception 'tip_credit_type_invalid' using errcode = '23514';
    end if;
  else
    if p_wallet_id is distinct from v_tip.buyer_id then
      raise exception 'tip_debit_wallet_mismatch' using errcode = '42501';
    end if;
    if v_amt is distinct from -round(coalesce(v_tip.amount, 0), 2) then
      raise exception 'tip_debit_amount_mismatch' using errcode = '23514';
    end if;
    if v_type is distinct from 'gorjeta_enviada' then
      raise exception 'tip_debit_type_invalid' using errcode = '23514';
    end if;
  end if;

  perform public.batata_ensure_wallet(p_wallet_id);

  insert into public.wallet_transactions (
    wallet_id,
    amount,
    type,
    description,
    tip_id
  ) values (
    p_wallet_id,
    v_amt,
    v_type,
    p_description,
    p_tip_id
  )
  on conflict (wallet_id, tip_id, type) where tip_id is not null do nothing;

  get diagnostics v_row_count = row_count;
  if v_row_count = 0 then
    return false;
  end if;

  update public.wallets
  set balance = round(balance + v_amt, 2)
  where id = p_wallet_id;

  return true;
end;
$function$
