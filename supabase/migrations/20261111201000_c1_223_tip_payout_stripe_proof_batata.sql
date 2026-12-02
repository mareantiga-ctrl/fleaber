-- SUPERSEDED BY ZIP224 — NÃO aplicar; ver tool/reports/224-fecho/APPLY_ORDER.md
-- ZIP223 — tip settle + payout finish exigem batata_stripe_verified_ops.
-- PREPARADO; NÃO aplicar em PROD sem autorização.
-- Supersede 20261111192000 (formato cs_/tr_ sozinho é insuficiente).

revoke all on function public.batata_settle_live_tip_from_stripe(uuid, text, integer)
  from public, anon, authenticated;
grant execute on function public.batata_settle_live_tip_from_stripe(uuid, text, integer)
  to service_role;

create or replace function public.batata_settle_live_tip_from_stripe(
  p_tip_id uuid,
  p_stripe_session_id text,
  p_paid_amount_cents integer
)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_tip public.live_tips%rowtype;
  v_note text;
  v_session text;
  v_expected_cents integer;
  v_role text := coalesce(auth.role(), '');
begin
  if v_role is distinct from 'service_role'
     and coalesce(current_setting('batata.wallet_internal', true), '') <> '1'
  then
    raise exception 'forbidden_tip_settle' using errcode = '42501';
  end if;

  if p_tip_id is null then
    return false;
  end if;

  v_session := nullif(trim(coalesce(p_stripe_session_id, '')), '');
  if v_session is null then
    raise exception 'tip_session_required';
  end if;

  if p_paid_amount_cents is null or p_paid_amount_cents < 100 then
    raise exception 'tip_paid_amount_invalid';
  end if;

  if v_session !~ '^cs_[A-Za-z0-9_]+' then
    raise exception 'tip_session_format_invalid';
  end if;

  -- Prova: Edge confirmou session.payment_status=paid via Stripe API.
  if not public.batata_stripe_has_verified_op(
    'tip_settle', v_session, null, p_tip_id, p_paid_amount_cents, null, null
  ) then
    raise exception 'stripe_tip_not_verified';
  end if;

  select * into v_tip
  from public.live_tips
  where id = p_tip_id
  for update;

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
    v_tip.seller_id,
    v_tip.id,
    v_tip.seller_amount,
    'gorjeta_recebida',
    v_note
  ) then
    return false;
  end if;

  insert into public.wallet_transactions (
    wallet_id, amount, type, description, tip_id
  ) values (
    v_tip.buyer_id,
    -round(v_tip.amount, 2),
    'gorjeta_enviada',
    coalesce(nullif(trim(v_note), ''), 'Gorjeta paga com cartão'),
    v_tip.id
  )
  on conflict (wallet_id, tip_id, type) where tip_id is not null do nothing;

  update public.live_tips
  set
    status = 'completed',
    completed_at = now(),
    stripe_session_id = v_session
  where id = v_tip.id;

  return true;
end;
$function$;

revoke all on function public.batata_settle_live_tip_from_stripe(uuid, text, integer)
  from public, anon, authenticated;
grant execute on function public.batata_settle_live_tip_from_stripe(uuid, text, integer)
  to service_role;

-- ========== payout finish ==========
revoke all on function public.batata_wallet_payout_finish(text, text, boolean)
  from public, anon, authenticated;
grant execute on function public.batata_wallet_payout_finish(text, text, boolean)
  to service_role;

create or replace function public.batata_wallet_payout_finish(
  p_idempotency_key text,
  p_stripe_transfer_id text,
  p_failed boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_row public.wallet_payout_ledger%rowtype;
  v_role text := coalesce(auth.role(), '');
  v_key text := nullif(trim(coalesce(p_idempotency_key, '')), '');
  v_tid text := nullif(trim(coalesce(p_stripe_transfer_id, '')), '');
begin
  if v_role is distinct from 'service_role'
     and coalesce(current_setting('batata.wallet_internal', true), '') <> '1'
  then
    raise exception 'forbidden_payout_finish' using errcode = '42501';
  end if;

  if v_key is null then
    return jsonb_build_object('ok', false, 'error', 'missing_idempotency_key');
  end if;

  select * into v_row
  from public.wallet_payout_ledger
  where idempotency_key = v_key
  for update;

  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;

  if v_row.status = 'transferred' then
    return jsonb_build_object(
      'ok', true,
      'idempotent', true,
      'status', 'transferred',
      'stripe_transfer_id', v_row.stripe_transfer_id
    );
  end if;

  if p_failed then
    -- Prova: Edge tentou Transfer e falhou (ou reconcile confirmou falha).
    if not public.batata_stripe_has_verified_op(
      'payout_fail', 'fail:' || v_key, null, null, null, v_key, null
    ) then
      return jsonb_build_object('ok', false, 'error', 'stripe_payout_fail_not_verified');
    end if;

    if v_row.status = 'debited' then
      update public.wallets
      set balance = balance + v_row.amount_eur,
          updated_at = now()
      where id = v_row.user_id;

      update public.wallet_payout_ledger
      set status = 'failed', updated_at = now()
      where idempotency_key = v_row.idempotency_key;

      insert into public.wallet_transactions (
        wallet_id, amount, type, description
      ) values (
        v_row.user_id,
        v_row.amount_eur,
        'reembolso',
        'Reversão levantamento falhado ' || v_row.idempotency_key
      );
    end if;
    return jsonb_build_object('ok', true, 'status', 'failed');
  end if;

  if v_tid is null or length(v_tid) < 3 then
    return jsonb_build_object('ok', false, 'error', 'missing_transfer_id');
  end if;

  if v_tid !~ '^tr_[A-Za-z0-9_]+' then
    return jsonb_build_object('ok', false, 'error', 'invalid_transfer_id_format');
  end if;

  if not public.batata_stripe_has_verified_op(
    'payout_finish', v_tid, null, null, null, v_key, null
  ) then
    return jsonb_build_object('ok', false, 'error', 'stripe_payout_not_verified');
  end if;

  update public.wallet_payout_ledger
  set status = 'transferred',
      stripe_transfer_id = v_tid,
      updated_at = now()
  where idempotency_key = v_row.idempotency_key;

  update public.wallet_transactions
  set description = 'Levantamento para conta bancária (' || v_tid || ')'
  where wallet_id = v_row.user_id
    and type = 'levantamento'
    and description = 'Levantamento pendente ' || v_row.idempotency_key;

  return jsonb_build_object(
    'ok', true,
    'status', 'transferred',
    'stripe_transfer_id', v_tid,
    'balance_after', v_row.balance_after
  );
end;
$function$;

revoke all on function public.batata_wallet_payout_finish(text, text, boolean)
  from public, anon, authenticated;
grant execute on function public.batata_wallet_payout_finish(text, text, boolean)
  to service_role;

notify pgrst, 'reload schema';
