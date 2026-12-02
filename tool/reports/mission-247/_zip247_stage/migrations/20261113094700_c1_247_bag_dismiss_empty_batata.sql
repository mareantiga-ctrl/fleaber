-- C1 ZIP 247 / A2 — Saco: dismiss terminal (expired/rejected) + empty-bag helpers.
-- Soft dismiss MUST NOT release stock again or emit financial events.
-- Cancel paths reuse existing RPCs (cancel_guaranteed / bag_remove_request).

-- ---------------------------------------------------------------------------
-- A) Soft-dismiss terminal rows from buyer bag UI (notes tag only)
-- ---------------------------------------------------------------------------
create or replace function public.batata_live_bag_dismiss_terminal(
  p_request_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_req public.live_reservation_requests%rowtype;
  v_notes text;
begin
  select * into v_req
  from public.live_reservation_requests
  where id = p_request_id
  for update;

  if v_req.id is null then
    return jsonb_build_object('ok', false, 'error', 'request_not_found');
  end if;

  if auth.uid() is null or auth.uid() <> v_req.buyer_id then
    return jsonb_build_object('ok', false, 'error', 'not_allowed');
  end if;

  -- Only terminal / already-cancelled UI states. Never active unpaid holds.
  if v_req.status not in ('expired', 'rejected', 'converted') then
    return jsonb_build_object(
      'ok', false,
      'error', 'not_terminal',
      'hint', 'use_cancel_or_remove_for_active'
    );
  end if;

  -- Converted (paid) cannot be dismissed as a cancel — buyer must use orders/refunds.
  if v_req.status = 'converted' then
    return jsonb_build_object(
      'ok', false,
      'error', 'paid_use_orders',
      'hint', 'open_orders_refund_flow'
    );
  end if;

  v_notes := coalesce(v_req.notes, '');
  if position('bag_dismissed' in lower(v_notes)) > 0 then
    -- Idempotent: already dismissed.
    return jsonb_build_object(
      'ok', true,
      'request_id', v_req.id,
      'already', true,
      'stock_touched', false
    );
  end if;

  update public.live_reservation_requests
  set
    notes = case
      when nullif(trim(v_notes), '') is null then 'bag_dismissed'
      else v_notes || ' | bag_dismissed'
    end,
    updated_at = now()
  where id = v_req.id;

  -- Explicitly: no stock release, no queue recompact, no wallet, no commerce event.
  return jsonb_build_object(
    'ok', true,
    'request_id', v_req.id,
    'status', v_req.status,
    'stock_touched', false,
    'finance_touched', false
  );
end;
$$;

revoke all on function public.batata_live_bag_dismiss_terminal(uuid)
  from public, anon;
grant execute on function public.batata_live_bag_dismiss_terminal(uuid)
  to authenticated, service_role;

comment on function public.batata_live_bag_dismiss_terminal(uuid) is
  'ZIP247/A2: buyer hides expired/rejected from bag UI. No stock/finance side effects. Idempotent.';

-- ---------------------------------------------------------------------------
-- B) Empty bag: cancel/remove all buyer-cancellable lines for one seller (or live)
--     Sequential, per-row RPCs — never bypasses RLS/finance.
-- ---------------------------------------------------------------------------
create or replace function public.batata_live_bag_empty_cancellable(
  p_seller_id uuid default null,
  p_live_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  r record;
  v_kind text;
  v_ok int := 0;
  v_fail int := 0;
  v_skip int := 0;
  v_res jsonb;
  v_errors jsonb := '[]'::jsonb;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'not_authenticated');
  end if;

  for r in
    select *
    from public.live_reservation_requests
    where buyer_id = v_uid
      and status in ('pending', 'accepted')
      and (p_seller_id is null or seller_id = p_seller_id)
      and (p_live_id is null or live_id = p_live_id)
      and coalesce(notes, '') not ilike '%bag_dismissed%'
      and coalesce(notes, '') not ilike '%bag_removed%'
      and coalesce(notes, '') not ilike '%bag_cancelled%'
    order by created_at asc
    for update
  loop
    v_kind := coalesce(nullif(trim(r.request_kind), ''), 'approval_pending');

    begin
      if r.status = 'accepted' and v_kind = 'guaranteed' then
        v_res := public.batata_commerce_cancel_guaranteed_reservation(r.id);
      else
        v_res := public.batata_live_bag_remove_request(r.id);
      end if;

      if coalesce((v_res->>'ok')::boolean, false) then
        v_ok := v_ok + 1;
      else
        v_fail := v_fail + 1;
        v_errors := v_errors || jsonb_build_array(jsonb_build_object(
          'request_id', r.id,
          'error', coalesce(v_res->>'error', 'unknown')
        ));
      end if;
    exception when others then
      v_fail := v_fail + 1;
      v_errors := v_errors || jsonb_build_array(jsonb_build_object(
        'request_id', r.id,
        'error', SQLERRM
      ));
    end;
  end loop;

  -- Terminal rows are NOT auto-dismissed by empty — buyer uses Remover do saco.
  return jsonb_build_object(
    'ok', true,
    'cancelled', v_ok,
    'failed', v_fail,
    'skipped_terminal', v_skip,
    'errors', v_errors
  );
end;
$$;

revoke all on function public.batata_live_bag_empty_cancellable(uuid, uuid)
  from public, anon;
grant execute on function public.batata_live_bag_empty_cancellable(uuid, uuid)
  to authenticated, service_role;

comment on function public.batata_live_bag_empty_cancellable(uuid, uuid) is
  'ZIP247/A2: empty bag for cancellable unpaid lines only. Paid/converted untouched.';

notify pgrst, 'reload schema';
