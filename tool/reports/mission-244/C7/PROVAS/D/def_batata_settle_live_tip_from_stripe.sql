CREATE OR REPLACE FUNCTION public.batata_settle_live_tip_from_stripe(p_tip_id uuid, p_stripe_session_id text, p_paid_amount_cents integer)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_tip public.live_tips%rowtype;
  v_note text;
  v_session text;
  v_expected_cents integer;
  v_role text := coalesce(auth.role(), '');
begin
  if v_role is distinct from 'service_role' then
    raise exception 'forbidden_tip_settle' using errcode = '42501';
  end if;

  if p_tip_id is null then
    return false;
  end if;

  v_session := nullif(trim(coalesce(p_stripe_session_id, '')), '');
  if v_session is null or v_session !~ '^cs_[A-Za-z0-9_]+' then
    raise exception 'tip_session_required';
  end if;

  if p_paid_amount_cents is null or p_paid_amount_cents < 100 then
    raise exception 'tip_paid_amount_invalid';
  end if;

  if not public.batata_stripe_has_verified_op(
    'tip_settle', v_session, null, p_tip_id, p_paid_amount_cents, null, null
  ) then
    raise exception 'stripe_tip_not_verified';
  end if;

  select * into v_tip from public.live_tips where id = p_tip_id for update;
  if not found then
    return false;
  end if;

  if v_tip.status = 'completed' then
    if v_tip.stripe_session_id is not null
       and v_tip.stripe_session_id is distinct from v_session then
      raise exception 'tip_already_settled_other_session';
    end if;
    return true;
  end if;

  if v_tip.status <> 'pending' or v_tip.payment_source <> 'stripe' then
    return false;
  end if;

  if v_tip.stripe_session_id is not null
     and v_tip.stripe_session_id is distinct from v_session then
    raise exception 'tip_session_mismatch';
  end if;

  v_expected_cents := round(v_tip.amount * 100)::integer;
  if p_paid_amount_cents is distinct from v_expected_cents then
    raise exception 'tip_amount_mismatch: paid=% expected=%',
      p_paid_amount_cents, v_expected_cents;
  end if;

  v_note := coalesce(v_tip.message, 'Gorjeta em direto');
  perform public.batata_ensure_wallet(v_tip.seller_id);
  perform public.batata_ensure_wallet(v_tip.buyer_id);

  if not public.batata_wallet_apply_tip_once(
    v_tip.seller_id, v_tip.id, v_tip.seller_amount, 'gorjeta_recebida', v_note
  ) then
    return false;
  end if;

  insert into public.wallet_transactions (
    wallet_id, amount, type, description, tip_id
  ) values (
    v_tip.buyer_id, -round(v_tip.amount, 2), 'gorjeta_enviada',
    coalesce(nullif(trim(v_note), ''), 'Gorjeta paga com cartão'), v_tip.id
  )
  on conflict (wallet_id, tip_id, type) where tip_id is not null do nothing;

  update public.live_tips
  set status = 'completed', completed_at = now(), stripe_session_id = v_session
  where id = v_tip.id;

  return true;
end;
$function$
