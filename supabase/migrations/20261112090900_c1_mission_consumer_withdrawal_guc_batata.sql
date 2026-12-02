-- C1 mission · C218-F-084
-- batata_start_consumer_withdrawal must set allow_internal_order_cols before UPDATE.

create or replace function public.batata_start_consumer_withdrawal(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.orders%rowtype;
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'auth_required');
  end if;

  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  if v_order.buyer_id is distinct from v_uid then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;
  if coalesce(v_order.commerce_channel, 'c2c') <> 'b2c' then
    return jsonb_build_object('ok', false, 'error', 'not_b2c');
  end if;
  if coalesce(nullif(trim(v_order.withdrawal_exception_code), ''), '') <> '' then
    return jsonb_build_object('ok', false, 'error', 'exception_applies');
  end if;
  if v_order.consumer_withdrawal_deadline_at is null
     or v_order.consumer_withdrawal_deadline_at < now() then
    return jsonb_build_object('ok', false, 'error', 'deadline_passed');
  end if;
  if coalesce(v_order.consumer_withdrawal_status, '') in (
    'requested', 'return_in_transit', 'open', 'refunded'
  ) then
    return jsonb_build_object('ok', true, 'idempotent', true,
      'status', v_order.consumer_withdrawal_status);
  end if;

  perform set_config('batata.allow_internal_order_cols', '1', true);

  update public.orders
  set consumer_withdrawal_status = 'requested',
      consumer_withdrawal_started_at = now(),
      funds_hold_until = greatest(
        coalesce(funds_hold_until, now()),
        coalesce(consumer_withdrawal_deadline_at, now()) + interval '14 days'
      )
  where id = p_order_id;

  return jsonb_build_object('ok', true, 'status', 'requested');
end;
$$;

revoke all on function public.batata_start_consumer_withdrawal(uuid)
  from public, anon;
grant execute on function public.batata_start_consumer_withdrawal(uuid)
  to authenticated, service_role;
