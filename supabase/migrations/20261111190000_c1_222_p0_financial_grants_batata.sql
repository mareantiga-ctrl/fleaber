-- SUPERSEDED BY ZIP224 — NÃO aplicar; ver tool/reports/224-fecho/APPLY_ORDER.md
-- SUPERSEDED BY ZIP223 — não aplicar isoladamente; usar migrations 2026111120*.sql (+ dispute/truncate de 193000 se ainda necessário).
-- ZIP222 / P0-01..03 / D2 — PREPARADO; NÃO aplicar em PROD sem autorização.
-- Revoga EXECUTE client-facing em RPCs financeiras SECURITY DEFINER
-- e exige service_role (ou GUC interno) no corpo.

-- ========== P0-01 finalize refund ==========
revoke all on function public.batata_finalize_stripe_order_refund(uuid, text, text, text, integer)
  from public, anon, authenticated;
grant execute on function public.batata_finalize_stripe_order_refund(uuid, text, text, text, integer)
  to service_role;

create or replace function public.batata_finalize_stripe_order_refund(
  p_order_id uuid,
  p_refund_id text,
  p_payment_intent_id text default null,
  p_session_id text default null,
  p_amount_cents integer default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_role text := coalesce(auth.role(), '');
  v_order public.orders%rowtype;
  v_status text;
  v_already boolean := false;
  v_terminal text;
begin
  -- Só Edge/service (webhook Stripe). Nunca anon/JWT comprador.
  if v_role is distinct from 'service_role'
     and coalesce(current_setting('batata.wallet_internal', true), '') <> '1'
     and coalesce(current_setting('batata.commerce_engine', true), '') <> '1'
  then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if p_order_id is null or nullif(trim(coalesce(p_refund_id, '')), '') is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_args');
  end if;

  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'order_not_found');
  end if;

  v_status := lower(trim(coalesce(v_order.status, '')));
  v_terminal := case when v_status = 'devolvida' then 'devolvida' else 'cancelado' end;

  if nullif(trim(coalesce(v_order.stripe_refund_id, '')), '') is not null then
    v_already := true;
    if v_status is distinct from v_terminal
       and v_status is distinct from 'cancelado'
       and v_status is distinct from 'cancelled'
       and v_status is distinct from 'devolvida' then
      update public.orders set status = v_terminal where id = p_order_id;
    end if;
    return jsonb_build_object(
      'ok', true,
      'idempotent', true,
      'already_refunded', true,
      'refund_id', v_order.stripe_refund_id,
      'status', coalesce(
        (select lower(trim(status)) from public.orders where id = p_order_id),
        v_terminal
      )
    );
  end if;

  update public.orders
  set
    stripe_refund_id = trim(p_refund_id),
    stripe_refunded_at = coalesce(stripe_refunded_at, now()),
    stripe_payment_intent_id = coalesce(
      nullif(trim(coalesce(p_payment_intent_id, '')), ''),
      stripe_payment_intent_id
    ),
    stripe_checkout_session_id = coalesce(
      nullif(trim(coalesce(p_session_id, '')), ''),
      stripe_checkout_session_id
    ),
    amount_paid_cents = coalesce(
      amount_paid_cents,
      case when p_amount_cents is not null and p_amount_cents > 0 then p_amount_cents else null end
    ),
    status = v_terminal
  where id = p_order_id;

  return jsonb_build_object(
    'ok', true,
    'idempotent', false,
    'already_refunded', false,
    'refund_id', trim(p_refund_id),
    'status', v_terminal
  );
end;
$function$;

revoke all on function public.batata_finalize_stripe_order_refund(uuid, text, text, text, integer)
  from public, anon, authenticated;
grant execute on function public.batata_finalize_stripe_order_refund(uuid, text, text, text, integer)
  to service_role;

-- ========== P0-02 settle tip ==========
revoke all on function public.batata_settle_live_tip_from_stripe(uuid, text, integer)
  from public, anon, authenticated;
grant execute on function public.batata_settle_live_tip_from_stripe(uuid, text, integer)
  to service_role;

-- Gate no corpo: o replace completo com verificação Stripe session
-- deve ser aplicado via Edge (create-live-tip-checkout) que já tem service key.
-- Aqui endurecemos role + não confiar só no cents do cliente sem GUC.
do $$
declare
  def text;
begin
  select pg_get_functiondef(p.oid) into def
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname = 'batata_settle_live_tip_from_stripe'
  limit 1;
  if def is null then
    raise notice 'settle tip missing — skip body patch';
    return;
  end if;
  if position('forbidden_tip_settle' in def) = 0 then
    -- Inject role gate after begin via wrapper note; full body kept in apply script.
    raise notice 'Apply tip settle body via tool/reports/222-fecho/sql/patch_settle_tip.sql';
  end if;
end $$;

-- ========== P0-03 payout finish ==========
revoke all on function public.batata_wallet_payout_finish(text, text, boolean)
  from public, anon, authenticated;
grant execute on function public.batata_wallet_payout_finish(text, text, boolean)
  to service_role;

-- ========== P1 partial dispute anon bypass ==========
revoke all on function public.batata_process_partial_refund_dispute(uuid, uuid, integer, text)
  from public, anon;
-- authenticated may keep if product needs; prefer service_role-only if Edge-only.
-- Auditar assinatura exacta antes de GRANT.

notify pgrst, 'reload schema';
