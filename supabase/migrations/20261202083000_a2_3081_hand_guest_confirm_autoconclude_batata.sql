-- A2-308.1 / C1 — F-A2-3081-011
-- Guest hand receipt confirm + auto-conclude stuck hand/entregue (funds release).
-- NO-GO comercial intacto. Soft-hold intacto. Seller still cannot mark concluido.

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
  set status = 'concluido',
      delivered_at = coalesce(delivered_at, timezone('utc', now()))
  where id = v_order.id;

  return jsonb_build_object('ok', true, 'order_id', v_order.id, 'status', 'concluido');
end;
$function$;

REVOKE ALL ON FUNCTION public.batata_guest_confirm_hand_receipt(uuid, text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.batata_guest_confirm_hand_receipt(uuid, text)
  TO anon, authenticated, service_role;

COMMENT ON FUNCTION public.batata_guest_confirm_hand_receipt(uuid, text) IS
  '308.1: guest (token) confirms hand receipt → concluido (wallet release trigger).';

-- Auto-conclude: hand enviado after 3 days; entregue (any) after 7 days without concluido.
CREATE OR REPLACE FUNCTION public.batata_auto_conclude_delivery_cron(p_limit int DEFAULT 50)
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
          and coalesce(o.shipped_at, o.updated_at, o.created_at)
              < timezone('utc', now()) - interval '3 days'
        )
        or (
          lower(coalesce(o.status, '')) = 'entregue'
          and coalesce(o.delivered_at, o.updated_at, o.created_at)
              < timezone('utc', now()) - interval '7 days'
        )
      )
      and o.wallet_release_processed_at is null
      and coalesce(nullif(trim(o.stripe_refund_id), ''), '') = ''
    order by o.created_at
    limit v_lim
  loop
    update public.orders
    set status = 'concluido',
        delivered_at = coalesce(delivered_at, timezone('utc', now()))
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

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'batata_auto_conclude_delivery') THEN
    PERFORM cron.unschedule('batata_auto_conclude_delivery');
  END IF;
  PERFORM cron.schedule(
    'batata_auto_conclude_delivery',
    '*/15 * * * *',
    $cron$select public.batata_auto_conclude_delivery_cron(50);$cron$
  );
EXCEPTION
  WHEN undefined_table THEN
    RAISE NOTICE 'cron.job missing — schedule skipped';
  WHEN others THEN
    RAISE NOTICE 'cron schedule batata_auto_conclude_delivery: %', SQLERRM;
END $$;

NOTIFY pgrst, 'reload schema';
