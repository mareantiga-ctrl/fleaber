-- SUPERSEDED BY ZIP224 — NÃO aplicar; ver tool/reports/224-fecho/APPLY_ORDER.md
-- SUPERSEDED BY ZIP223 — não aplicar isoladamente; usar migrations 2026111120*.sql (+ dispute/truncate de 193000 se ainda necessário).
-- ZIP222 / P0-02 + P0-03 — PREPARADO; NÃO aplicar em PROD sem autorização.
-- Gate service_role no corpo + revoke client EXECUTE.
-- Tip: não confiar só em p_paid_amount_cents sem executor privilegiado
-- (verificação Stripe real fica na Edge create-live-tip-checkout / webhook).

-- ========== tip settle ==========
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
  -- forbidden_tip_settle: só Edge/service (webhook / settle pós-checkout Stripe).
  if v_role is distinct from 'service_role'
     and coalesce(current_setting('batata.wallet_internal', true), '') <> '1'
     and coalesce(current_setting('batata.commerce_engine', true), '') <> '1'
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

  -- Sessão deve parecer Checkout Session Stripe (cs_…) — anti string arbitrária.
  if v_session !~ '^cs_[A-Za-z0-9_]+' then
    raise exception 'tip_session_format_invalid';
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
    wallet_id,
    amount,
    type,
    description,
    tip_id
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
begin
  if v_role is distinct from 'service_role'
     and coalesce(current_setting('batata.wallet_internal', true), '') <> '1'
  then
    raise exception 'forbidden_payout_finish' using errcode = '42501';
  end if;

  select * into v_row
  from public.wallet_payout_ledger
  where idempotency_key = trim(p_idempotency_key)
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

  if p_stripe_transfer_id is null or length(trim(p_stripe_transfer_id)) < 3 then
    return jsonb_build_object('ok', false, 'error', 'missing_transfer_id');
  end if;

  -- Transfer id deve parecer Stripe (tr_…) — anti string arbitrária.
  if trim(p_stripe_transfer_id) !~ '^tr_[A-Za-z0-9_]+' then
    return jsonb_build_object('ok', false, 'error', 'invalid_transfer_id_format');
  end if;

  update public.wallet_payout_ledger
  set status = 'transferred',
      stripe_transfer_id = trim(p_stripe_transfer_id),
      updated_at = now()
  where idempotency_key = v_row.idempotency_key;

  update public.wallet_transactions
  set description = 'Levantamento para conta bancária (' || trim(p_stripe_transfer_id) || ')'
  where wallet_id = v_row.user_id
    and type = 'levantamento'
    and description = 'Levantamento pendente ' || v_row.idempotency_key;

  return jsonb_build_object(
    'ok', true,
    'status', 'transferred',
    'stripe_transfer_id', trim(p_stripe_transfer_id),
    'balance_after', v_row.balance_after
  );
end;
$function$;

revoke all on function public.batata_wallet_payout_finish(text, text, boolean)
  from public, anon, authenticated;
grant execute on function public.batata_wallet_payout_finish(text, text, boolean)
  to service_role;

notify pgrst, 'reload schema';
