-- A2-310 — Align hand auto-conclude + guest hand confirm with real orders schema.
-- Schema check (PROD bpmpkzwnrbmuqnhgdscf): orders has shipped_at, created_at, dpd_delivered_at;
-- NO orders.updated_at; NO orders.delivered_at.
-- C3/A4 309: cron batata_auto_conclude_delivery failed every */15 on o.updated_at.
-- Soft-hold 300 NOT reintroduced. NO-GO. Stripe TEST. DPD commercial OFF.
-- Does NOT add columns. Does NOT invent commercial rules.

CREATE OR REPLACE FUNCTION public.batata_auto_conclude_delivery_cron(p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  r record;
  v_n int := 0;
  v_lim int := greatest(1, least(coalesce(p_limit, 50), 200));
begin
  -- Engine / cron context (no JWT).
  perform set_config('batata.allow_internal_order_cols', '1', true);
  perform set_config('batata.allow_order_status_transition', '1', true);

  for r in
    select o.id
    from public.orders o
    where (
        (
          public.batata_shipping_method_is_hand(coalesce(o.shipping_method, ''))
          and lower(coalesce(o.status, '')) = 'enviado'
          and coalesce(o.shipped_at, o.created_at)
              < timezone('utc', now()) - interval '3 days'
        )
        or (
          lower(coalesce(o.status, '')) = 'entregue'
          and coalesce(o.dpd_delivered_at, o.shipped_at, o.created_at)
              < timezone('utc', now()) - interval '7 days'
        )
      )
      and o.wallet_release_processed_at is null
      and coalesce(nullif(trim(o.stripe_refund_id), ''), '') = ''
    order by o.created_at
    limit v_lim
  loop
    update public.orders
    set status = 'concluido'
    where id = r.id
      and lower(coalesce(status, '')) in ('enviado', 'entregue');
    if found then
      v_n := v_n + 1;
    end if;
  end loop;

  return jsonb_build_object('ok', true, 'concluded', v_n);
end;
$function$;

REVOKE ALL ON FUNCTION public.batata_auto_conclude_delivery_cron(int)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.batata_auto_conclude_delivery_cron(int)
  TO service_role;

COMMENT ON FUNCTION public.batata_auto_conclude_delivery_cron(int) IS
  'A2-310: auto-conclude hand enviado>3d / entregue>7d using shipped_at|dpd_delivered_at|created_at (no orders.updated_at/delivered_at).';

-- Same schema bug: guest confirm wrote bare delivered_at (column missing).
CREATE OR REPLACE FUNCTION public.batata_guest_confirm_hand_receipt(
  p_order_id uuid,
  p_guest_token text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_tok text := trim(coalesce(p_guest_token, ''));
  v_hash text;
  v_guest uuid;
  v_order public.orders%rowtype;
begin
  if p_order_id is null then
    return jsonb_build_object('ok', false, 'error', 'missing_order');
  end if;
  if length(v_tok) < 32 then
    return jsonb_build_object('ok', false, 'error', 'invalid_guest_token');
  end if;
  v_hash := encode(extensions.digest(v_tok, 'sha256'), 'hex');

  select g.id into v_guest
  from public.commerce_guest_sessions g
  where g.token_hash = v_hash
    and g.revoked_at is null
    and g.expires_at > timezone('utc', now())
  limit 1;
  if v_guest is null then
    return jsonb_build_object('ok', false, 'error', 'guest_not_found');
  end if;

  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  if v_order.guest_session_id is distinct from v_guest then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;
  if v_order.buyer_id is not null then
    return jsonb_build_object('ok', false, 'error', 'not_guest_order');
  end if;
  if not public.batata_shipping_method_is_hand(coalesce(v_order.shipping_method, '')) then
    return jsonb_build_object('ok', false, 'error', 'not_hand');
  end if;
  if lower(coalesce(v_order.status, '')) = 'concluido' then
    return jsonb_build_object('ok', true, 'already', true, 'order_id', v_order.id);
  end if;
  if lower(coalesce(v_order.status, '')) not in ('enviado', 'entregue') then
    return jsonb_build_object(
      'ok', false,
      'error', 'invalid_status',
      'status', v_order.status
    );
  end if;

  perform set_config('batata.allow_internal_order_cols', '1', true);
  perform set_config('batata.allow_order_status_transition', '1', true);

  update public.orders
  set status = 'concluido'
  where id = v_order.id;

  return jsonb_build_object('ok', true, 'order_id', v_order.id, 'status', 'concluido');
end;
$function$;

REVOKE ALL ON FUNCTION public.batata_guest_confirm_hand_receipt(uuid, text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.batata_guest_confirm_hand_receipt(uuid, text)
  TO anon, authenticated, service_role;

COMMENT ON FUNCTION public.batata_guest_confirm_hand_receipt(uuid, text) IS
  'A2-310: guest hand receipt → concluido (no orders.delivered_at write; column absent).';

NOTIFY pgrst, 'reload schema';
