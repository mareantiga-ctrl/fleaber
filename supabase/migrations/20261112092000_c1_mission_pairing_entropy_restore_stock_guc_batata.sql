-- C1 mission · pairing entropy 8 dígitos + rate mais apertado;
-- restore_stock trigger GUC + REVOKE client EXECUTE;
-- GUC residual em RPCs autenticadas que UPDATE orders.
-- Reversível: reaplicar defs anteriores + GRANT.

begin;

-- ---------------------------------------------------------------------------
-- 1) Pairing create: 8 dígitos (espaço 1e8)
-- ---------------------------------------------------------------------------
create or replace function public.batata_ps_create_pairing(p_live_id uuid, p_device_id_hint text DEFAULT NULL::text)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public', 'extensions'
as $function$
declare
  v_uid uuid := auth.uid();
  v_seller_id uuid;
  v_live public.lives%rowtype;
  v_code text;
  v_token text;
  v_hash text;
  v_device text := coalesce(nullif(trim(p_device_id_hint), ''), 'ps-reader-pc');
  v_attempt int := 0;
  v_is_helper boolean := false;
  v_ttl interval := interval '2 minutes';
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'not_authenticated');
  end if;

  select * into v_live from public.lives where id = p_live_id;
  if v_live.id is null then
    return jsonb_build_object('ok', false, 'error', 'live_not_found');
  end if;

  v_seller_id := coalesce(v_live.seller_id, v_live.vendedor_id);

  if v_seller_id is distinct from v_uid
     and not public.batata_staff_has_permission(v_seller_id, 'can_manage_reservations') then
    return jsonb_build_object('ok', false, 'error', 'not_allowed');
  end if;

  if public.batata_live_is_draft(p_live_id)
     and not public.batata_is_admin() then
    return jsonb_build_object('ok', false, 'error', 'live_not_public');
  end if;

  if not public.batata_live_is_broadcasting(p_live_id)
     and not (public.batata_live_is_draft(p_live_id) and public.batata_is_admin()) then
    return jsonb_build_object('ok', false, 'error', 'live_ended');
  end if;

  v_is_helper := v_seller_id is distinct from v_uid;

  if v_is_helper and not public.batata_live_is_broadcasting(p_live_id) then
    return jsonb_build_object('ok', false, 'error', 'live_not_active');
  end if;

  update public.ps_pairing_sessions
  set expires_at = least(expires_at, now() - interval '1 second')
  where live_id = p_live_id
    and claimed_at is null
    and expires_at > now();

  loop
    v_attempt := v_attempt + 1;
    -- 8 dígitos (P3-D2-234-007): espaço 1e8 vs 1e6
    v_code := lpad((floor(random() * 100000000))::int::text, 8, '0');
    exit when not exists (
      select 1 from public.ps_pairing_sessions s
      where s.code = v_code and s.claimed_at is null and s.expires_at > now()
    );
    exit when v_attempt > 20;
  end loop;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  v_hash := encode(extensions.digest(v_token, 'sha256'), 'hex');

  insert into public.seller_device_tokens (
    seller_id, device_id, token_hash, label, created_by
  ) values (
    v_seller_id,
    v_device,
    v_hash,
    'PS Reader ' || to_char(now(), 'YYYY-MM-DD HH24:MI'),
    v_uid
  )
  on conflict (seller_id, device_id) do update
  set
    token_hash = excluded.token_hash,
    label = excluded.label,
    created_by = excluded.created_by,
    revoked_at = null,
    created_at = now();

  insert into public.ps_pairing_sessions (
    seller_id, live_id, code, device_token_plain, device_id_hint, expires_at
  ) values (
    v_seller_id,
    p_live_id,
    v_code,
    v_token,
    v_device,
    now() + v_ttl
  );

  return jsonb_build_object(
    'ok', true,
    'code', v_code,
    'expires_at', (now() + v_ttl),
    'ttl_seconds', 120,
    'live_id', p_live_id,
    'live_title', coalesce(v_live.title, 'Live'),
    'device_id', v_device,
    'created_by_helper', v_is_helper,
    'digits', 8
  );
end;
$function$;

-- ---------------------------------------------------------------------------
-- 2) Pairing claim: rate IP/device 12/h (era 40); global 100/h (era 200)
--    Aceita 6 ou 8 dígitos (códigos ativos TTL 2 min).
-- ---------------------------------------------------------------------------
create or replace function public.batata_ps_claim_pairing(
  p_code text,
  p_device_id text,
  p_app_version text default null,
  p_client_ip text default null
)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_row public.ps_pairing_sessions%rowtype;
  v_ctx jsonb;
  v_device text := coalesce(nullif(trim(coalesce(p_device_id, '')), ''), 'ps-reader-pc');
  v_ip text := left(lower(trim(coalesce(p_client_ip, ''))), 64);
  v_window timestamptz := date_trunc('hour', now());
  v_hits int := 0;
  v_rate_key text;
  v_code text := trim(coalesce(p_code, ''));
begin
  if v_code !~ '^\d{6}$' and v_code !~ '^\d{8}$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;

  v_rate_key := 'ps_claim:global';
  insert into public.batata_anon_rate_limits (rate_key, rpc, window_start, hits)
  values (v_rate_key, 'batata_ps_claim_pairing', v_window, 1)
  on conflict (rate_key, rpc, window_start) do update
  set hits = public.batata_anon_rate_limits.hits + 1
  returning hits into v_hits;
  if v_hits > 100 then
    return jsonb_build_object('ok', false, 'error', 'rate_limited', 'scope', 'global');
  end if;

  if v_ip <> '' and v_ip not in ('unknown', 'null', 'undefined') then
    v_rate_key := 'ps_claim:ip:' || v_ip;
    insert into public.batata_anon_rate_limits (rate_key, rpc, window_start, hits)
    values (v_rate_key, 'batata_ps_claim_pairing', v_window, 1)
    on conflict (rate_key, rpc, window_start) do update
    set hits = public.batata_anon_rate_limits.hits + 1
    returning hits into v_hits;
    if v_hits > 12 then
      return jsonb_build_object('ok', false, 'error', 'rate_limited', 'scope', 'ip');
    end if;
  end if;

  v_rate_key := 'ps_claim:dev:' || lower(left(v_device, 120));
  insert into public.batata_anon_rate_limits (rate_key, rpc, window_start, hits)
  values (v_rate_key, 'batata_ps_claim_pairing', v_window, 1)
  on conflict (rate_key, rpc, window_start) do update
  set hits = public.batata_anon_rate_limits.hits + 1
  returning hits into v_hits;
  if v_hits > 12 then
    return jsonb_build_object('ok', false, 'error', 'rate_limited', 'scope', 'device');
  end if;

  select * into v_row
  from public.ps_pairing_sessions s
  where s.code = v_code
    and s.claimed_at is null
    and s.expires_at > now()
  for update skip locked
  limit 1;

  if v_row.id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_or_expired_code');
  end if;

  update public.ps_pairing_sessions
  set
    claimed_at = now(),
    claimed_device_id = nullif(trim(coalesce(p_device_id, '')), '')
  where id = v_row.id;

  v_ctx := public.batata_ps_live_context(v_row.live_id);

  insert into public.ps_reader_heartbeats (
    seller_id, live_id, device_id, status, app_version, paired_at, last_seen_at
  ) values (
    v_row.seller_id,
    v_row.live_id,
    coalesce(nullif(trim(p_device_id), ''), v_row.device_id_hint, 'ps-reader-pc'),
    'paired',
    nullif(trim(coalesce(p_app_version, '')), ''),
    now(),
    now()
  )
  on conflict (seller_id, device_id) do update
  set
    live_id = excluded.live_id,
    status = 'paired',
    app_version = excluded.app_version,
    paired_at = now(),
    last_seen_at = now();

  return jsonb_build_object(
    'ok', true,
    'live_id', v_row.live_id,
    'device_token', v_row.device_token_plain,
    'device_id', coalesce(nullif(trim(p_device_id), ''), v_row.device_id_hint),
    'seller_id', v_row.seller_id,
    'live_context', v_ctx
  );
end;
$function$;

revoke all on function public.batata_ps_claim_pairing(text, text, text, text) from public, anon, authenticated;
grant execute on function public.batata_ps_claim_pairing(text, text, text, text) to service_role;

-- ---------------------------------------------------------------------------
-- 3) restore_stock trigger: GUC + revoke client EXECUTE
-- ---------------------------------------------------------------------------
create or replace function public.batata_restore_stock_on_stripe_refund()
 returns trigger
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_units int;
  v_cleared int;
begin
  if TG_OP <> 'UPDATE' then
    return NEW;
  end if;
  if coalesce(nullif(trim(coalesce(NEW.stripe_refund_id, '')), ''), '') = '' then
    return NEW;
  end if;
  if coalesce(nullif(trim(coalesce(OLD.stripe_refund_id, '')), ''), '') <> '' then
    return NEW;
  end if;
  if NEW.product_id is null then
    return NEW;
  end if;
  if lower(trim(coalesce(NEW.status, ''))) not in (
    'devolvida', 'cancelado', 'cancelled', 'canceled'
  ) then
    return NEW;
  end if;
  v_units := NEW.stock_units_applied;
  if v_units is null or v_units <= 0 then
    return NEW;
  end if;

  perform set_config('batata.allow_internal_order_cols', '1', true);

  update public.orders
     set stock_units_applied = null
   where id = NEW.id
     and stock_units_applied is not null;
  get diagnostics v_cleared = row_count;
  if v_cleared = 0 then
    return NEW;
  end if;
  update public.products
     set quantity = coalesce(quantity, 0) + v_units,
         is_sold = false,
         list_on_marketplace = true
   where id = NEW.product_id;
  return NEW;
end;
$function$;

revoke all on function public.batata_restore_stock_on_stripe_refund() from public, anon, authenticated;

commit;
