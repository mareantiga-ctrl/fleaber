-- C1 mission: restore service_role-only on tip mint + reservation convert;
-- revoke client EXECUTE on trigger/audit helpers wrongly exposed via PostgREST.
-- Reversible: re-GRANT if a legitimate client path is proven.

begin;

-- 1) Tip ledger mint — JWT must not credit/debit wallets directly (RT-D-P0).
revoke all on function public.batata_wallet_apply_tip_once(uuid, uuid, numeric, text, text)
  from public, anon, authenticated;
grant execute on function public.batata_wallet_apply_tip_once(uuid, uuid, numeric, text, text)
  to service_role;
-- SECURITY DEFINER callers owned by postgres (e.g. send_live_tip) keep owner rights.

-- 2) Stripe reservation convert — Edge/service only (APP-SEC-004).
do $$
declare
  r record;
begin
  for r in
    select p.oid, pg_get_function_identity_arguments(p.oid) as args
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname = 'batata_live_reservation_stripe_convert'
  loop
    execute format(
      'revoke all on function public.batata_live_reservation_stripe_convert(%s) from public, anon, authenticated',
      r.args
    );
    execute format(
      'grant execute on function public.batata_live_reservation_stripe_convert(%s) to service_role',
      r.args
    );
  end loop;
end $$;

-- Defense in depth: refuse non-service JWT even if grants regress.
create or replace function public.batata_live_reservation_stripe_convert(
  p_request_id uuid,
  p_order_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_req public.live_reservation_requests%rowtype;
  v_item_qty int := 1;
  v_reserved_qty int := 0;
  v_converted_qty int := 0;
  v_next_status text;
  v_role text := coalesce(auth.role(), '');
begin
  if v_role is distinct from 'service_role' then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  select * into v_req
  from public.live_reservation_requests
  where id = p_request_id
  for update;

  if v_req.id is null then
    return jsonb_build_object('ok', false, 'error', 'request_not_found');
  end if;

  if v_req.status not in ('pending', 'accepted') then
    return jsonb_build_object(
      'ok', false,
      'error', 'invalid_status',
      'status', v_req.status
    );
  end if;

  update public.live_reservation_requests
  set
    status = 'converted',
    notes = case
      when p_order_id is not null then
        coalesce(notes || ' | ', '') || 'stripe_paid:' || p_order_id::text
      else coalesce(notes, 'stripe_paid')
    end,
    updated_at = now()
  where id = v_req.id;

  v_item_qty := public.batata_live_item_total_qty(v_req.live_item_id);

  select coalesce(sum(r.requested_qty), 0)::int
  into v_reserved_qty
  from public.live_reservation_requests r
  where r.live_item_id = v_req.live_item_id
    and r.status in ('accepted', 'converted');

  select coalesce(sum(r.requested_qty), 0)::int
  into v_converted_qty
  from public.live_reservation_requests r
  where r.live_item_id = v_req.live_item_id
    and r.status = 'converted';

  perform public.batata_recompute_live_item_status(v_req.live_item_id);
  perform public.batata_maybe_fomo_last_unit(v_req.live_item_id);

  select coalesce(status, '') into v_next_status
  from public.live_items
  where id = v_req.live_item_id;

  return jsonb_build_object(
    'ok', true,
    'request_id', v_req.id,
    'live_item_id', v_req.live_item_id,
    'item_status', v_next_status
  );
end;
$function$;

revoke all on function public.batata_live_reservation_stripe_convert(uuid, uuid)
  from public, anon, authenticated;
grant execute on function public.batata_live_reservation_stripe_convert(uuid, uuid)
  to service_role;

-- 3) Trigger / audit helpers — not client RPCs.
revoke all on function public.batata_release_wallet_on_positive_buyer_review()
  from public, anon, authenticated;
revoke all on function public.batata_assert_wallet_rpc_grants()
  from public, anon, authenticated;
grant execute on function public.batata_assert_wallet_rpc_grants()
  to service_role;

-- 4) Tip from wallet needs session; drop anon EXECUTE noise.
revoke all on function public.batata_send_live_tip_from_wallet(uuid, uuid, numeric, text)
  from public, anon;
grant execute on function public.batata_send_live_tip_from_wallet(uuid, uuid, numeric, text)
  to authenticated, service_role;

-- 5) mark sold — keep authenticated (seller/staff gate inside); drop anon.
revoke all on function public.batata_mark_live_item_sold(uuid)
  from public, anon;
grant execute on function public.batata_mark_live_item_sold(uuid)
  to authenticated, service_role;

commit;
