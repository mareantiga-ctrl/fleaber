-- C1 mission · batch GUC for authenticated order updaters (variant of weight/delivery).
-- Only functions that still lack allow_internal_order_cols.
CREATE OR REPLACE FUNCTION public.batata_ship_clock_pause(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_order public.orders%rowtype;
  v_rem integer;
begin
  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  if v_order.ship_by_at is null then
    return jsonb_build_object('ok', true, 'paused', false, 'reason', 'no_ship_by');
  end if;
  if v_order.ship_clock_paused_at is not null then
    return jsonb_build_object('ok', true, 'paused', true, 'already', true);
  end if;
  v_rem := greatest(0, extract(epoch from (v_order.ship_by_at - now()))::int);
  perform set_config('batata.allow_internal_order_cols', '1', true);
  update public.orders set
    ship_clock_paused_at = now(),
    ship_deadline_paused_remaining_seconds = v_rem
  where id = p_order_id;
  return jsonb_build_object('ok', true, 'paused', true, 'remaining_seconds', v_rem);
end;
$function$;

CREATE OR REPLACE FUNCTION public.batata_ship_clock_resume(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_order public.orders%rowtype;
  v_rem integer;
begin
  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  if v_order.ship_clock_paused_at is null then
    if v_order.ship_by_at is null
       and public.batata_flag_enabled('order_ship_deadline_enabled') then
  perform set_config('batata.allow_internal_order_cols', '1', true);
      update public.orders set
        ship_by_at = public.batata_add_business_days(now(), 5)
      where id = p_order_id;
      return jsonb_build_object('ok', true, 'started', true);
    end if;
    return jsonb_build_object('ok', true, 'paused', false);
  end if;
  v_rem := coalesce(v_order.ship_deadline_paused_remaining_seconds, 0);
  update public.orders set
    ship_by_at = now() + make_interval(secs => v_rem),
    ship_clock_paused_at = null,
    ship_deadline_paused_remaining_seconds = null
  where id = p_order_id;
  return jsonb_build_object('ok', true, 'resumed', true, 'ship_by_at', now() + make_interval(secs => v_rem));
end;
$function$;

CREATE OR REPLACE FUNCTION public.batata_mark_shipping_adjustment_paid(p_adjustment_id uuid, p_payment_intent_id text, p_checkout_session_id text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_adj public.order_shipping_adjustments%rowtype;
begin
  select * into v_adj from public.order_shipping_adjustments
  where id = p_adjustment_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  if v_adj.status = 'paid' then
    return jsonb_build_object('ok', true, 'already', true);
  end if;
  if v_adj.status <> 'pending' then
    return jsonb_build_object('ok', false, 'error', 'status_blocked', 'status', v_adj.status);
  end if;

  update public.order_shipping_adjustments set
    status = 'paid',
    paid_at = now(),
    stripe_payment_intent_id = p_payment_intent_id,
    stripe_checkout_session_id = coalesce(p_checkout_session_id, stripe_checkout_session_id),
    updated_at = now()
  where id = p_adjustment_id;

  perform set_config('batata.allow_internal_order_cols', '1', true);
  update public.orders set
    shipping_delta_status = 'paid',
    weight_confirm_status = 'delta_paid',
    shipping_weight_charged_band = v_adj.band_to,
    shipping_cents_charged = coalesce(shipping_cents_charged, 0) + v_adj.shipping_delta_cents
  where id = v_adj.order_id;

  perform public.batata_ship_clock_resume(v_adj.order_id);

  return jsonb_build_object('ok', true, 'order_id', v_adj.order_id);
end;
$function$;

CREATE OR REPLACE FUNCTION public.batata_buyer_finalize_checkout(p_buyer_id uuid, p_keep_sid text, p_order_ids uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_ids uuid[];
  v_keep text := trim(coalesce(p_keep_sid, ''));
  v_winner text;
  v_expire text[] := array[]::text[];
  r record;
  v_best_n int := -1;
  v_pending uuid[];
begin
  if p_buyer_id is null or length(v_keep) < 3 then
    return jsonb_build_object('ok', false, 'error', 'invalid_args');
  end if;

  perform pg_advisory_xact_lock(
    ('x' || substr(md5('batata_bag_claim:' || p_buyer_id::text), 1, 16))::bit(64)::bigint
  );

  -- Universo = pending do buyer ∪ ids pedidos (cobre bag∥single)
  select coalesce(array_agg(distinct o.id), array[]::uuid[]) into v_pending
  from public.orders o
  where o.buyer_id = p_buyer_id
    and o.status in (
      'reserva_pendente', 'reservado',
      'aguarda_confirmacao', 'aguarda_pagamento', 'premio_rifa'
    );

  select coalesce(array_agg(x order by x), array[]::uuid[]) into v_ids
  from (
    select unnest(coalesce(p_order_ids, array[]::uuid[])) as x
    union
    select unnest(coalesce(v_pending, array[]::uuid[]))
  ) s
  where x is not null;

  -- Winner = cs_ com mais linhas pending; empate → p_keep se empatar em count
  for r in
    select trim(stripe_checkout_session_id) as sid, count(*)::int as n
    from public.orders
    where buyer_id = p_buyer_id
      and id = any (v_ids)
      and stripe_checkout_session_id like 'cs_%'
    group by trim(stripe_checkout_session_id)
  loop
    if r.n > v_best_n
       or (r.n = v_best_n and r.sid = v_keep)
       or (r.n = v_best_n and v_winner is null) then
      v_best_n := r.n;
      v_winner := r.sid;
    end if;
  end loop;

  if v_winner is null then
    v_winner := v_keep;
  end if;

  -- Preferir keep se empatar em nº de linhas
  if v_keep like 'cs_%' then
    if (
      select count(*)::int from public.orders
      where buyer_id = p_buyer_id and id = any (v_ids)
        and trim(stripe_checkout_session_id) = v_keep
    ) >= (
      select count(*)::int from public.orders
      where buyer_id = p_buyer_id and id = any (v_ids)
        and trim(stripe_checkout_session_id) = v_winner
    ) then
      -- só se keep ainda está no ledger OU keep ainda não escrito (n=0) e winner=keep
      if exists (
        select 1 from public.orders
        where buyer_id = p_buyer_id and id = any (v_ids)
          and trim(stripe_checkout_session_id) = v_keep
      ) or v_winner = v_keep then
        if (
          select count(*)::int from public.orders
          where buyer_id = p_buyer_id and id = any (v_ids)
            and trim(stripe_checkout_session_id) = v_keep
        ) = (
          select count(*)::int from public.orders
          where buyer_id = p_buyer_id and id = any (v_ids)
            and trim(stripe_checkout_session_id) = v_winner
        ) then
          v_winner := v_keep;
        end if;
      end if;
    end if;
  end if;

  for r in
    select distinct trim(stripe_checkout_session_id) as sid
    from public.orders
    where buyer_id = p_buyer_id
      and id = any (v_ids)
      and stripe_checkout_session_id like 'cs_%'
      and trim(stripe_checkout_session_id) is distinct from v_winner
  loop
    v_expire := array_append(v_expire, r.sid);
  end loop;

  -- Também expirar keep se perdeu (órfã nunca escrita no ledger)
  if v_keep like 'cs_%' and v_keep is distinct from v_winner then
    if not (v_keep = any (v_expire)) then
      v_expire := array_append(v_expire, v_keep);
    end if;
  end if;

  if cardinality(v_expire) > 0 then
  perform set_config('batata.allow_internal_order_cols', '1', true);
    update public.orders
    set stripe_checkout_session_id = null
    where buyer_id = p_buyer_id
      and trim(coalesce(stripe_checkout_session_id, '')) = any (v_expire);
  end if;

  -- Gravar winner em todas as lines do keep (pedido actual) se ganhámos
  if v_winner = v_keep and cardinality(coalesce(p_order_ids, array[]::uuid[])) > 0 then
    update public.orders
    set stripe_checkout_session_id = v_winner
    where id = any (p_order_ids)
      and status in (
        'reserva_pendente', 'reservado',
        'aguarda_confirmacao', 'aguarda_pagamento', 'premio_rifa'
      );
  end if;

  -- Publicar resultado no mutex para waiters (antes de apagar)
  update public.batata_checkout_mutex
  set claim_token = coalesce(claim_token, ''),
      expires_at = now() + interval '30 seconds'
  where buyer_id = p_buyer_id;

  -- Libertar mutex do buyer (outro checkout legítimo mais tarde)
  delete from public.batata_checkout_mutex where buyer_id = p_buyer_id;

  return jsonb_build_object(
    'ok', true,
    'winner_sid', v_winner,
    'expire_sids', to_jsonb(coalesce(v_expire, array[]::text[])),
    'we_won', (v_winner = v_keep)
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.batata_bag_checkout_claim(p_order_ids uuid[], p_claim_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_ids uuid[];
  r record;
  v_sid text;
  v_any_cs text := null;
  v_any_other_claim boolean := false;
  v_buyer_busy boolean := false;
  v_expired boolean;
  v_ms bigint;
  v_now_ms bigint := (extract(epoch from clock_timestamp()) * 1000)::bigint;
  v_ttl_ms bigint := 120000;
  v_skew_ms bigint := 60000;
  v_updated int := 0;
  v_buyer uuid;
  v_mutex_token text;
  v_mutex_exp timestamptz;
begin
  if p_order_ids is null or cardinality(p_order_ids) < 1
     or length(trim(coalesce(p_claim_token, ''))) < 12 then
    return jsonb_build_object('ok', false, 'error', 'invalid_args');
  end if;

  select array_agg(x order by x) into v_ids
  from (select distinct unnest(p_order_ids) as x) s
  where x is not null;

  if v_ids is null or cardinality(v_ids) < 1 then
    return jsonb_build_object('ok', false, 'error', 'invalid_args');
  end if;

  select buyer_id into v_buyer from public.orders where id = v_ids[1];
  if v_buyer is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_args');
  end if;

  perform pg_advisory_xact_lock(
    ('x' || substr(md5('batata_bag_claim:' || v_buyer::text), 1, 16))::bit(64)::bigint
  );

  delete from public.batata_checkout_mutex
  where buyer_id = v_buyer and expires_at < now();

  -- Qualquer cs_ pending do buyer (não só p_order_ids) → reuse
  for r in
    select trim(o.stripe_checkout_session_id) as sid
    from public.orders o
    where o.buyer_id = v_buyer
      and o.status in (
        'reserva_pendente', 'reservado',
        'aguarda_confirmacao', 'aguarda_pagamento', 'premio_rifa'
      )
      and o.stripe_checkout_session_id like 'cs_%'
    order by
      case when o.id = any (v_ids) then 0 else 1 end,
      o.id
  loop
    v_any_cs := r.sid;
    exit;
  end loop;

  if v_any_cs is not null then
    delete from public.batata_checkout_mutex where buyer_id = v_buyer;
    return jsonb_build_object(
      'ok', true, 'action', 'reuse', 'session_id', v_any_cs
    );
  end if;

  select claim_token, expires_at into v_mutex_token, v_mutex_exp
  from public.batata_checkout_mutex
  where buyer_id = v_buyer
  for update;

  if v_mutex_token is not null
     and v_mutex_token is distinct from trim(p_claim_token)
     and v_mutex_exp > now() then
    return jsonb_build_object(
      'ok', true, 'action', 'wait', 'session_id', null
    );
  end if;

  for r in
    select id, stripe_checkout_session_id
    from public.orders
    where id = any(v_ids)
    order by id
    for update
  loop
    v_sid := nullif(trim(coalesce(r.stripe_checkout_session_id, '')), '');
    if v_sid is not null and v_sid like 'cs_%' then
      v_any_cs := v_sid;
    elsif v_sid is not null and v_sid like 'claiming:%'
          and v_sid is distinct from trim(p_claim_token) then
      v_expired := false;
      if v_sid ~ '^claiming:[0-9]{10,13}:' then
        begin
          v_ms := substring(v_sid from '^claiming:([0-9]{10,13}):')::bigint;
          if v_ms > v_now_ms + v_skew_ms then
            v_expired := true;
          elsif v_now_ms - v_ms > v_ttl_ms then
            v_expired := true;
          else
            v_any_other_claim := true;
          end if;
        exception when others then
          v_expired := true;
        end;
      else
        v_expired := true;
      end if;
      if v_expired then
  perform set_config('batata.allow_internal_order_cols', '1', true);
        update public.orders
        set stripe_checkout_session_id = null
        where id = r.id
          and stripe_checkout_session_id = v_sid;
      end if;
    end if;
  end loop;

  if v_any_cs is not null then
    delete from public.batata_checkout_mutex where buyer_id = v_buyer;
    return jsonb_build_object(
      'ok', true, 'action', 'reuse', 'session_id', v_any_cs
    );
  end if;

  if v_any_other_claim then
    return jsonb_build_object(
      'ok', true, 'action', 'wait', 'session_id', null
    );
  end if;

  select exists (
    select 1
    from public.orders o
    where o.buyer_id = v_buyer
      and o.status in (
        'reserva_pendente', 'reservado',
        'aguarda_confirmacao', 'aguarda_pagamento', 'premio_rifa'
      )
      and o.stripe_checkout_session_id like 'claiming:%'
      and o.stripe_checkout_session_id is distinct from trim(p_claim_token)
      and (
        o.stripe_checkout_session_id !~ '^claiming:[0-9]{10,13}:'
        or (
          (extract(epoch from clock_timestamp()) * 1000)::bigint
            - substring(o.stripe_checkout_session_id from '^claiming:([0-9]{10,13}):')::bigint
        ) <= 120000
      )
  ) into v_buyer_busy;

  if v_buyer_busy then
    return jsonb_build_object(
      'ok', true, 'action', 'wait', 'session_id', null
    );
  end if;

  update public.orders
  set stripe_checkout_session_id = trim(p_claim_token)
  where id = any(v_ids)
    and (
      stripe_checkout_session_id is null
      or nullif(trim(stripe_checkout_session_id), '') is null
      or stripe_checkout_session_id = trim(p_claim_token)
    );
  get diagnostics v_updated = row_count;

  if v_updated < cardinality(v_ids) then
    for r in
      select stripe_checkout_session_id as sid
      from public.orders
      where id = any(v_ids)
        and stripe_checkout_session_id is not null
        and stripe_checkout_session_id is distinct from trim(p_claim_token)
    loop
      if trim(r.sid) like 'cs_%' then
        return jsonb_build_object(
          'ok', true, 'action', 'reuse', 'session_id', trim(r.sid)
        );
      end if;
    end loop;
    return jsonb_build_object(
      'ok', true, 'action', 'wait', 'session_id', null
    );
  end if;

  insert into public.batata_checkout_mutex (buyer_id, claim_token, order_ids, expires_at)
  values (v_buyer, trim(p_claim_token), v_ids, now() + interval '120 seconds')
  on conflict (buyer_id) do update
    set claim_token = excluded.claim_token,
        order_ids = excluded.order_ids,
        expires_at = excluded.expires_at
  where public.batata_checkout_mutex.claim_token = trim(p_claim_token)
     or public.batata_checkout_mutex.expires_at < now();

  if not exists (
    select 1 from public.batata_checkout_mutex
    where buyer_id = v_buyer
      and claim_token = trim(p_claim_token)
  ) then
    return jsonb_build_object(
      'ok', true, 'action', 'wait', 'session_id', null
    );
  end if;

  return jsonb_build_object(
    'ok', true, 'action', 'create', 'session_id', null
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.batata_commerce_checkout_release(p_attempt_id uuid, p_reason text DEFAULT 'released'::text, p_guest_token text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_att public.commerce_checkout_attempts%rowtype;
  v_status text;
  v_n int := 0;
begin
  select * into v_att from public.commerce_checkout_attempts where id = p_attempt_id;
  if v_att.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;

  if not public.batata_commerce_actor_owns_attempt(v_att, p_guest_token) then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;

  if v_att.status = 'payment_succeeded' then
    return jsonb_build_object('ok', true, 'skipped', true, 'reason', 'already_succeeded');
  end if;

  update public.commerce_checkout_holds
  set status = 'released', released_at = timezone('utc', now())
  where attempt_id = p_attempt_id and status = 'active';
  get diagnostics v_n = row_count;

  if lower(trim(coalesce(p_reason, ''))) in ('timed_out', 'timeout') then
    v_status := 'timed_out';
  elsif lower(trim(coalesce(p_reason, ''))) like '%technical%'
     or lower(trim(coalesce(p_reason, ''))) like '%fail%' then
    v_status := 'payment_failed_technical';
  else
    v_status := 'payment_abandoned';
  end if;

  update public.commerce_checkout_attempts
  set status = v_status, updated_at = timezone('utc', now())
  where id = p_attempt_id
    and status is distinct from 'payment_succeeded';

  perform set_config('batata.allow_internal_order_cols', '1', true);
  update public.orders o
  set status = 'cancelado',
      expiry_reason = case
        when v_status = 'timed_out' then 'payment_processing'
        when v_status = 'payment_failed_technical' then 'payment_provider_technical_failure'
        else 'buyer_abandonment'
      end
  where o.checkout_attempt_id = p_attempt_id
    and lower(trim(coalesce(o.status, ''))) in (
      'reserva_pendente', 'pendente', 'aguarda_pagamento', 'aguarda_confirmacao', 'reservado'
    );

  -- Guests: never D25 failure
  return jsonb_build_object(
    'ok', true,
    'holds_released', v_n,
    'status', v_status,
    'no_trust_failure', true,
    'guest_trust_skipped', (v_att.buyer_id is null)
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.batata_claim_checkout_session_slot(p_order_id uuid, p_claim_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_sid text;
  v_status text;
  v_claimed text;
begin
  if p_order_id is null or length(trim(coalesce(p_claim_token, ''))) < 12 then
    return jsonb_build_object('ok', false, 'error', 'invalid_args');
  end if;

  select stripe_checkout_session_id, status
  into v_sid, v_status
  from public.orders
  where id = p_order_id
  for update;

  if not found then
    return jsonb_build_object('ok', false, 'error', 'order_not_found');
  end if;

  v_sid := nullif(trim(coalesce(v_sid, '')), '');

  -- Já tem Session Stripe real
  if v_sid is not null and v_sid like 'cs_%' then
    return jsonb_build_object(
      'ok', true,
      'action', 'reuse',
      'session_id', v_sid,
      'status', v_status
    );
  end if;

  -- Outro worker a criar (claiming:…)
  if v_sid is not null and v_sid like 'claiming:%' then
    return jsonb_build_object(
      'ok', true,
      'action', 'wait',
      'session_id', v_sid,
      'status', v_status
    );
  end if;

  -- Slot livre → claim
  perform set_config('batata.allow_internal_order_cols', '1', true);
  update public.orders
  set stripe_checkout_session_id = trim(p_claim_token)
  where id = p_order_id
    and (
      stripe_checkout_session_id is null
      or nullif(trim(stripe_checkout_session_id), '') is null
    )
  returning stripe_checkout_session_id into v_claimed;

  if v_claimed is null then
    -- Perdeu a race — ler de novo
    select stripe_checkout_session_id into v_sid
    from public.orders where id = p_order_id;
    return jsonb_build_object(
      'ok', true,
      'action', case
        when coalesce(v_sid, '') like 'cs_%' then 'reuse'
        else 'wait'
      end,
      'session_id', v_sid
    );
  end if;

  return jsonb_build_object(
    'ok', true,
    'action', 'create',
    'session_id', v_claimed,
    'status', v_status
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.batata_mark_consumer_withdrawal_refunded(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_role text := coalesce(auth.role(), '');
begin
  if v_role <> 'service_role' and not public.batata_is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;
  perform set_config('batata.allow_internal_order_cols', '1', true);
  update public.orders
  set consumer_withdrawal_status = 'refunded',
      funds_hold_until = least(coalesce(funds_hold_until, now()), now())
  where id = p_order_id
    and coalesce(consumer_withdrawal_status, '') in (
      'requested', 'return_in_transit', 'open'
    );
  return jsonb_build_object('ok', true);
end;
$function$;

CREATE OR REPLACE FUNCTION public.batata_stamp_order_commerce_channel(p_order_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_seller uuid;
  v_verified boolean := false;
  v_exc text;
begin
  select o.seller_id, p.withdrawal_exception_code
    into v_seller, v_exc
  from public.orders o
  left join public.products p on p.id = o.product_id
  where o.id = p_order_id;

  if v_seller is null then
    return;
  end if;

  select exists (
    select 1 from public.seller_trade_profiles t
    where t.user_id = v_seller
      and t.is_trader = true
      and t.verification_status = 'verified'
  ) into v_verified;

  perform set_config('batata.allow_internal_order_cols', '1', true);
  update public.orders
  set
    seller_professional_at_pay = v_verified,
    commerce_channel = case when v_verified then 'b2c' else 'c2c' end,
    withdrawal_exception_code = coalesce(withdrawal_exception_code, v_exc)
  where id = p_order_id
    and (
      commerce_channel is null
      or seller_professional_at_pay is distinct from v_verified
    );
end;
$function$;

CREATE OR REPLACE FUNCTION public.batata_generate_auto_feedback(p_now timestamp with time zone DEFAULT now())
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_order record;
  v_chat record;
  v_inserted integer := 0;
  v_changed boolean;
begin
  for v_order in
    select o.id, o.buyer_id, o.seller_id, o.product_id
    from public.orders o
    where o.status = 'concluido'
      and o.completed_at is not null
      and o.completed_at <= p_now - interval '48 hours'
      and o.auto_feedback_processed_at is null
      and not exists (
        select 1
        from public.order_disputes od
        where od.order_id = o.id
          and od.status in (
            'aberta',
            'respondida_vendedor',
            'respondida_comprador',
            'escalada_fleaber'
          )
      )
  loop
    v_changed := false;

    if v_order.seller_id is not null
       and not exists (
         select 1
         from public.reviews r
         where r.order_id = v_order.id
           and r.author_role in ('buyer', 'comprador')
       ) then
      insert into public.reviews (
        target_id,
        buyer_id,
        stars,
        comment,
        is_automatic,
        target_type,
        author_role,
        order_id
      ) values (
        v_order.seller_id,
        v_order.buyer_id,
        5,
        'Avaliação automática: venda concluída sem feedback no prazo.',
        true,
        'seller',
        'comprador',
        v_order.id
      );
      v_inserted := v_inserted + 1;
      v_changed := true;
    end if;

    if v_order.buyer_id is not null
       and not exists (
         select 1
         from public.reviews r
         where r.order_id = v_order.id
           and r.author_role in ('seller', 'vendedor')
       ) then
      insert into public.reviews (
        target_id,
        buyer_id,
        stars,
        comment,
        is_automatic,
        target_type,
        author_role,
        order_id
      ) values (
        v_order.buyer_id,
        v_order.seller_id,
        5,
        'Avaliação automática: encomenda concluída sem feedback no prazo.',
        true,
        'buyer',
        'vendedor',
        v_order.id
      );
      v_inserted := v_inserted + 1;
      v_changed := true;
    end if;

    select c.id, c.user_a, c.user_b
    into v_chat
    from public.chats c
    where c.product_id = v_order.product_id
      and (
        (c.user_a = v_order.buyer_id and c.user_b = v_order.seller_id)
        or (c.user_a = v_order.seller_id and c.user_b = v_order.buyer_id)
      )
    order by c.created_at desc
    limit 1;

    if v_chat.id is not null
       and not exists (
         select 1
         from public.chat_messages cm
         where cm.chat_id = v_chat.id
           and cm.text like 'FLEABER_JSON_V1:%auto_feedback_generated%'
           and cm.text like '%' || v_order.id::text || '%'
       ) then
      insert into public.chat_messages (
        sender_id,
        receiver_id,
        is_read,
        text,
        chat_id,
        is_reservation
      ) values (
        v_order.seller_id,
        v_order.buyer_id,
        false,
        'FLEABER_JSON_V1:' || jsonb_build_object(
          'kind', 'auto_feedback_generated',
          'order_id', v_order.id,
          'message', 'O sistema gerou automaticamente avaliações de 5 estrelas para comprador e vendedor porque passou o prazo sem avaliação manual.',
          'v', 1
        )::text,
        v_chat.id,
        true
      );

      update public.chats
      set last_message = 'Feedback automático: 5 estrelas geradas',
          last_message_time = p_now
      where id = v_chat.id;

      v_changed := true;
    end if;

    begin
      perform public.batata_release_seller_wallet_for_order(v_order.id);
    exception
      when undefined_function then
        null;
    end;

  perform set_config('batata.allow_internal_order_cols', '1', true);
    update public.orders
    set auto_feedback_processed_at = p_now
    where id = v_order.id;
  end loop;

  return v_inserted;
end;
$function$;

