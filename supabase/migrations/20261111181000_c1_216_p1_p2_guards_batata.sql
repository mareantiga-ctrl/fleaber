-- ZIP 216 — P1/P2 guards: system msg, obligations, weight/delivery freeze, notify

-- ---------------------------------------------------------------------------
-- C211-F-005: system message — label Fleaber Staff só service_role/ops
-- ---------------------------------------------------------------------------
create or replace function public.batata_live_system_message(
  p_live_id uuid,
  p_body text,
  p_sender_label text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_seller uuid;
  v_body text := trim(coalesce(p_body, ''));
  v_norm text;
  v_stem text;
  v_window timestamptz := date_trunc('hour', now());
  v_hits int := 0;
  v_allowed boolean := false;
  v_is_ops boolean := false;
  v_participant boolean := false;
  v_seller_fomo boolean := false;
  v_label text;
begin
  if p_live_id is null or v_body = '' then
    return jsonb_build_object('ok', false, 'error', 'invalid_payload');
  end if;
  if char_length(v_body) > 400 then
    return jsonb_build_object('ok', false, 'error', 'body_too_long');
  end if;
  if v_uid is null and v_role is distinct from 'service_role' then
    return jsonb_build_object('ok', false, 'error', 'not_authenticated');
  end if;

  select coalesce(seller_id, vendedor_id) into v_seller from public.lives where id = p_live_id;
  if v_seller is null then
    return jsonb_build_object('ok', false, 'error', 'live_not_found');
  end if;

  if v_role = 'service_role' then
    v_is_ops := true;
  else
    v_is_ops := v_uid = v_seller
      or public.batata_staff_has_permission(v_seller, 'can_manage_chat');
  end if;

  v_norm := lower(normalize(v_body, NFKC));
  v_norm := regexp_replace(v_norm, E'[\u200b\u200c\u200d\ufeff\u2800-\u28ff\u00ad\u2060]', '', 'g');
  v_norm := regexp_replace(v_norm, '[0-9]', '', 'g');
  v_norm := translate(
    v_norm,
    E'áàâãäéèêëíìîïóòôõöúùûüçоОаАсСſօოäöüßѕ'
      || E'ａｂｃｄｅｆｇｈｉｊｋｌｍｎｏｐｑｒｓｔｕｖｗｘｙｚ',
    E'aaaaaeeeeiiiiooooouuuucoaassoaoousss'
      || E'abcdefghijklmnopqrstuvwxyz'
  );
  v_norm := regexp_replace(v_norm, '[-_./]+', ' ', 'g');
  v_stem := regexp_replace(v_norm, '[^a-z\s]', '', 'g');
  v_stem := regexp_replace(v_stem, '\s+', ' ', 'g');
  v_stem := trim(v_stem);

  if v_is_ops and (
       v_stem ~ 'ultima unidade'
    or v_stem ~ 'esgotado'
  ) then
    v_allowed := true;
    v_seller_fomo := true;
  end if;

  if v_stem ~ 'bem ?vindos'
     or v_stem ~ 'directo esta a comecar'
     or v_stem ~ 'o directo esta a comecar'
     or v_stem ~ 'recusaste o pedido'
     or v_stem ~ 'pedido de .+ aguarda'
     or v_stem ~ 'reservou( para o saco| )'
     or v_stem ~ 'reserva cancelada'
     or v_stem = 'sistema'
  then
    v_allowed := true;
  end if;

  if not v_allowed then
    return jsonb_build_object('ok', false, 'error', 'purchase_announce_via_broadcast_only');
  end if;

  if not v_seller_fomo then
    if v_body like '%🔥%' or v_body like '%🛒%' or v_body like '%💨%'
       or v_body like '%⚡%' or v_body like '%🧨%' then
      return jsonb_build_object('ok', false, 'error', 'purchase_announce_via_broadcast_only');
    end if;
  end if;

  if v_role is distinct from 'service_role' then
    if not v_is_ops then
      select exists(
        select 1
        from public.live_reservation_requests r
        where r.live_id = p_live_id
          and r.buyer_id = v_uid
          and r.status in ('pending', 'accepted', 'rejected', 'converted')
      ) into v_participant;
      if not coalesce(v_participant, false) then
        return jsonb_build_object('ok', false, 'error', 'not_allowed');
      end if;
    end if;

    insert into public.batata_rpc_rate_limits (uid, rpc, window_start, hits)
    values (v_uid, 'batata_live_system_message', v_window, 1)
    on conflict (uid, rpc, window_start) do update
    set hits = public.batata_rpc_rate_limits.hits + 1
    returning hits into v_hits;
    if v_hits > 60 then
      return jsonb_build_object('ok', false, 'error', 'rate_limited');
    end if;
  end if;

  if exists (
    select 1
    from public.live_messages m
    where m.live_id = p_live_id
      and m.body = v_body
      and m.created_at > now() - interval '45 seconds'
  ) then
    return jsonb_build_object('ok', true, 'duplicate', true);
  end if;

  v_label := coalesce(nullif(trim(p_sender_label), ''), 'Sistema');
  -- C211-F-005: impersonar «Fleaber Staff» / staff só service_role ou seller ops
  if lower(v_label) ~ '(fleaber[[:space:]]*staff|staff[[:space:]]*fleaber|moderador|admin)' then
    if v_role is distinct from 'service_role' and not v_is_ops then
      v_label := 'Sistema';
    end if;
  end if;
  if not v_is_ops and v_role is distinct from 'service_role' then
    -- comprador participante: nunca escolhe label custom
    v_label := 'Sistema';
  end if;

  insert into public.live_messages (live_id, user_id, kind, body, sender_label)
  values (
    p_live_id,
    coalesce(v_uid, v_seller),
    'system',
    v_body,
    v_label
  );
  return jsonb_build_object('ok', true);
end;
$function$;

-- ---------------------------------------------------------------------------
-- C211-F-002 / C7-F-035 / C8-R02: obligations — sem active_orders de terceiros
-- ---------------------------------------------------------------------------
create or replace function public.batata_account_has_active_obligations(p_user_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $function$
declare
  v_active_orders int := 0;
  v_open_disputes int := 0;
  v_active_lives int := 0;
  v_wallet_balance numeric := 0;
  v_reasons text[] := '{}';
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_self boolean := false;
begin
  if p_user_id is null then
    return jsonb_build_object('blocked', true, 'reasons', jsonb_build_array('user_id_required'));
  end if;

  v_self :=
    v_role = 'service_role'
    or (v_uid is not null and v_uid = p_user_id);

  if not v_self then
    -- Terceiros: só boolean blocked genérico (sem contagens)
    return jsonb_build_object(
      'blocked', null,
      'reasons', '[]'::jsonb,
      'active_orders', null,
      'open_disputes', null,
      'active_lives', null,
      'wallet_balance', null
    );
  end if;

  select count(*)::int into v_active_orders
  from public.orders o
  where (o.buyer_id = p_user_id or o.seller_id = p_user_id)
    and lower(trim(coalesce(o.status, ''))) not in (
      'concluido', 'concluído', 'cancelado', 'cancelled', 'devolvida'
    );

  select count(*)::int into v_open_disputes
  from public.order_disputes d
  join public.orders o on o.id = d.order_id
  where (o.buyer_id = p_user_id or o.seller_id = p_user_id)
    and lower(trim(coalesce(d.status, ''))) is distinct from 'recusada'
    and lower(trim(coalesce(d.status, ''))) is distinct from 'resolvida'
    and lower(trim(coalesce(d.status, ''))) is distinct from 'fechada';

  begin
    select count(*)::int into v_active_lives
    from public.lives l
    where coalesce(l.seller_id, l.vendedor_id) = p_user_id
      and coalesce(l.is_active, false) = true;
  exception when undefined_table then
    v_active_lives := 0;
  end;

  begin
    select coalesce(w.balance, 0) into v_wallet_balance
    from public.wallets w
    where w.id = p_user_id;
  exception when others then
    v_wallet_balance := 0;
  end;

  if v_active_orders > 0 then
    v_reasons := array_append(v_reasons, 'active_orders:' || v_active_orders::text);
  end if;
  if v_open_disputes > 0 then
    v_reasons := array_append(v_reasons, 'open_disputes:' || v_open_disputes::text);
  end if;
  if v_active_lives > 0 then
    v_reasons := array_append(v_reasons, 'active_lives:' || v_active_lives::text);
  end if;
  if coalesce(v_wallet_balance, 0) > 0.009 then
    v_reasons := array_append(v_reasons, 'wallet_balance:' || v_wallet_balance::text);
  end if;

  return jsonb_build_object(
    'blocked', coalesce(array_length(v_reasons, 1), 0) > 0,
    'reasons', to_jsonb(v_reasons),
    'active_orders', v_active_orders,
    'open_disputes', v_open_disputes,
    'active_lives', v_active_lives,
    'wallet_balance', v_wallet_balance
  );
end;
$function$;

comment on function public.batata_account_has_active_obligations(uuid) is
  'ZIP216 C211-F-002/C7-F-035: contagens só self/service_role';

-- ---------------------------------------------------------------------------
-- Patch money_cols: peso pós-pago + delivery_* + ship_by / delta / withdrawal
-- (recria função completa a partir de PROD + extensões)
-- ---------------------------------------------------------------------------
-- Aplicado via apply script que faz surgical append se necessário.
-- Aqui: create or replace com corpo completo lido do dump + patches.

notify pgrst, 'reload schema';
