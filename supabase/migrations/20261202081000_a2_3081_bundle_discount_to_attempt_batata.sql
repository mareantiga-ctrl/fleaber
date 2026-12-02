-- A2-308.1 / C1 — F-A2-3081-001
-- Aligns order contracts + attempt to product_bundles.total_eur (service_role only).
-- Called by create-payment-intent before charging. Fail-closed at Edge if ok≠true.

CREATE OR REPLACE FUNCTION public.batata_bundle_apply_total_to_attempt(p_attempt_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  v_bundle_id uuid;
  v_target int;
  v_cur int;
  v_acc int := 0;
  v_n int;
  v_i int := 0;
  r record;
  v_line int;
  v_new int;
  v_unit int;
begin
  if coalesce(auth.role(), '') is distinct from 'service_role' then
    return jsonb_build_object('ok', false, 'error', 'service_role_only');
  end if;
  if p_attempt_id is null then
    return jsonb_build_object('ok', false, 'error', 'missing_attempt');
  end if;

  select o.bundle_id into v_bundle_id
  from public.orders o
  where o.checkout_attempt_id = p_attempt_id and o.bundle_id is not null
  limit 1;
  if v_bundle_id is null then
    return jsonb_build_object('ok', true, 'skipped', 'no_bundle');
  end if;

  select round(b.total_eur * 100)::int into v_target
  from public.product_bundles b where b.id = v_bundle_id;

  select coalesce(sum(o.contract_unit_cents * greatest(coalesce(o.contract_qty, o.quantity, 1), 1)), 0)::int,
         count(*)::int
    into v_cur, v_n
  from public.orders o
  where o.checkout_attempt_id = p_attempt_id
    and lower(coalesce(o.status, '')) not in (
      'cancelado', 'cancelled', 'canceled', 'expirado', 'expired'
    );

  if v_target is null or v_target <= 0 or v_target >= v_cur or v_n < 1 then
    return jsonb_build_object(
      'ok', true,
      'skipped', 'no_discount',
      'items_cents', v_cur,
      'target_cents', v_target
    );
  end if;

  perform set_config('batata.allow_internal_order_cols', '1', true);

  for r in
    select o.id,
           o.contract_unit_cents as u,
           greatest(coalesce(o.contract_qty, o.quantity, 1), 1)::int as q
    from public.orders o
    where o.checkout_attempt_id = p_attempt_id
      and lower(coalesce(o.status, '')) not in (
        'cancelado', 'cancelled', 'canceled', 'expirado', 'expired'
      )
    order by o.created_at, o.id
  loop
    v_i := v_i + 1;
    v_line := r.u * r.q;
    if v_i = v_n then
      v_new := v_target - v_acc;
    else
      v_new := round(v_line::numeric * v_target / v_cur)::int;
    end if;
    if v_new < 1 then
      v_new := 1;
    end if;
    v_acc := v_acc + v_new;
    v_unit := greatest(1, (v_new / r.q)::int);
    -- Last unit absorbs remainder so Σ unit*qty == v_new when possible.
    if v_unit * r.q <> v_new and r.q = 1 then
      v_unit := v_new;
    end if;
    update public.orders
       set contract_unit_cents = v_unit,
           price_total = round(v_new / 100.0, 2)
     where id = r.id;
  end loop;

  return jsonb_build_object(
    'ok', true,
    'items_cents', v_target,
    'bundle_id', v_bundle_id,
    'attempt_id', p_attempt_id
  );
end;
$function$;

REVOKE ALL ON FUNCTION public.batata_bundle_apply_total_to_attempt(uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.batata_bundle_apply_total_to_attempt(uuid)
  TO service_role;

COMMENT ON FUNCTION public.batata_bundle_apply_total_to_attempt(uuid) IS
  'A2-308.1: service_role only — align attempt/contracts to product_bundles.total_eur before CPI.';

NOTIFY pgrst, 'reload schema';
