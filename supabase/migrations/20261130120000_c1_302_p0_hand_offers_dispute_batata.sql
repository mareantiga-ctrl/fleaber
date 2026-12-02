-- C1-302 — P0/P1 structural fixes (301/301.1)
-- 1) Hand enviado: set allow_internal_order_cols (stamp shipped_at + money guard)
-- 2) price_offer / price_offer_outcome: NÃO exigir order_id (ainda não existe)
-- 3) stripe_disputes: grants mínimos service_role para evidence path
-- BATATA: não reintroduzir soft-hold nem piso €1/40%.

-- ---------------------------------------------------------------------------
-- F-A2-299-002 — Marcar enviado (mão)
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
    return jsonb_build_object(
      'ok', false,
      'error', 'not_hand_delivery',
      'shipping_method', v_ord.shipping_method
    );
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

  -- Idempotente
  if lower(trim(coalesce(v_ord.status, ''))) = 'enviado' then
    return jsonb_build_object(
      'ok', true,
      'order_id', v_ord.id,
      'status', v_ord.status,
      'duplicate', true
    );
  end if;

  begin
    perform set_config('batata.allow_order_status_transition', '1', true);
  exception when others then null;
  end;
  -- C1-302: stamp shipped_at (BEFORE trigger) altera NEW.shipped_at → money_cols
  -- exige allow_internal_order_cols. GUC é local à transacção (não vaza).
  begin
    perform set_config('batata.allow_internal_order_cols', '1', true);
  exception when others then null;
  end;

  update public.orders
  set status = 'enviado'
  where id = v_ord.id
  returning * into v_ord;

  return jsonb_build_object(
    'ok', true,
    'order_id', v_ord.id,
    'status', v_ord.status,
    'shipped_at', v_ord.shipped_at
  );
end;
$$;

revoke all on function public.batata_seller_mark_hand_enviado(uuid) from public, anon;
grant execute on function public.batata_seller_mark_hand_enviado(uuid)
  to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- F-A3-301-OFFER-CARD / ACCEPT — remove price_offer* from v_needs_order
-- Patch prod assert function surgically via replace of needs list.
-- ---------------------------------------------------------------------------
do $$
declare
  src text;
  patched text;
begin
  select pg_get_functiondef(oid) into src
  from pg_proc
  where proname = 'batata_chat_messages_assert_json_card'
    and prokind = 'f'
  order by oid desc
  limit 1;

  if src is null then
    raise notice 'batata_chat_messages_assert_json_card missing — skip offer card patch';
    return;
  end if;

  -- Remove price_offer_outcome and price_offer from the needs-order list only.
  patched := src;
  patched := replace(
    patched,
    '''reservation_request_outcome'', ''price_offer_outcome'',',
    '''reservation_request_outcome'','
  );
  patched := replace(
    patched,
    '''seguro_fleaber_paid'', ''price_offer'', ''order_dispute_opened''',
    '''seguro_fleaber_paid'', ''order_dispute_opened'''
  );

  if patched = src then
    -- alternate formatting without spaces
    patched := replace(
      patched,
      '''reservation_request_outcome'',''price_offer_outcome'',',
      '''reservation_request_outcome'','
    );
    patched := replace(
      patched,
      '''seguro_fleaber_paid'',''price_offer'',''order_dispute_opened''',
      '''seguro_fleaber_paid'',''order_dispute_opened'''
    );
  end if;

  if patched is distinct from src then
    execute patched;
    raise notice 'offer card order_id requirement removed from assert_json_card';
  else
    raise notice 'offer card patch no-op (pattern mismatch) — check prod source';
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- F-A2-3011-005 — dispute evidence: service_role needs table access
-- Minimal grants only (no broaden to anon/authenticated beyond existing).
-- ---------------------------------------------------------------------------
do $$
begin
  if to_regclass('public.stripe_disputes') is not null then
    grant select, insert, update on public.stripe_disputes to service_role;
  end if;
  if to_regclass('public.order_disputes') is not null then
    grant select, insert, update on public.order_disputes to service_role;
  end if;
exception when others then
  raise notice 'dispute grants soft-fail: %', SQLERRM;
end $$;

notify pgrst, 'reload schema';
