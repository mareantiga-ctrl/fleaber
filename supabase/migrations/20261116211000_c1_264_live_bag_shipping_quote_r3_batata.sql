-- Mission 264 / R3 — live bag editable shipping quotes (ISOLATED, flag OFF).
-- Buyer may ALWAYS edit the bag after seller confirms shipping.
-- Confirmations bind to composition_hash; edits mark prior quotes stale.
-- DO NOT enable in production until independent C3 audit + owner GO.

-- Feature flag (default OFF)
create table if not exists public.fleaber_feature_flags (
  key text primary key,
  enabled boolean not null default false,
  note text,
  updated_at timestamptz not null default now()
);

insert into public.fleaber_feature_flags (key, enabled, note)
values (
  'live_bag_editable_shipping_quote',
  false,
  '264 R3 — OFF until C3 + owner authorization'
)
on conflict (key) do update
set note = excluded.note,
    updated_at = now();
-- Never force-enable on conflict.

create table if not exists public.live_bag_shipping_quotes (
  id uuid primary key default gen_random_uuid(),
  live_id uuid not null references public.lives(id) on delete cascade,
  buyer_id uuid not null,
  seller_id uuid not null,
  composition_hash text not null,
  composition_json jsonb not null,
  status text not null
    check (status in ('pending', 'confirmed', 'stale', 'cancelled', 'expired')),
  version int not null default 1,
  shipping_cents int,
  shipping_modality text
    check (
      shipping_modality is null
      or shipping_modality in ('shop_to_shop', 'shop_to_home', 'hand')
    ),
  shipping_weight_kg numeric,
  request_idempotency_key text,
  confirm_idempotency_key text,
  seller_note text,
  requested_at timestamptz not null default now(),
  confirmed_at timestamptz,
  stale_at timestamptz,
  expires_at timestamptz not null default (now() + interval '2 hours'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists live_bag_shipping_quotes_request_idem_uidx
  on public.live_bag_shipping_quotes (buyer_id, request_idempotency_key)
  where request_idempotency_key is not null;

create unique index if not exists live_bag_shipping_quotes_confirm_idem_uidx
  on public.live_bag_shipping_quotes (id, confirm_idempotency_key)
  where confirm_idempotency_key is not null;

create index if not exists live_bag_shipping_quotes_live_buyer_idx
  on public.live_bag_shipping_quotes (live_id, buyer_id, requested_at desc);

create index if not exists live_bag_shipping_quotes_seller_pending_idx
  on public.live_bag_shipping_quotes (seller_id, status, requested_at desc);

alter table public.live_bag_shipping_quotes enable row level security;

drop policy if exists live_bag_shipping_quotes_select_parties on public.live_bag_shipping_quotes;
create policy live_bag_shipping_quotes_select_parties
  on public.live_bag_shipping_quotes
  for select
  to authenticated
  using (auth.uid() = buyer_id or auth.uid() = seller_id);

-- Mutations only via SECURITY DEFINER RPCs (no direct insert/update for clients)
revoke insert, update, delete on public.live_bag_shipping_quotes from anon, authenticated;
grant select on public.live_bag_shipping_quotes to authenticated;
grant all on public.live_bag_shipping_quotes to service_role;

create or replace function public.batata_live_bag_quote_feature_on()
returns boolean
language sql
stable
security definer
set search_path to 'public'
as $$
  select coalesce(
    (select enabled from public.fleaber_feature_flags
     where key = 'live_bag_editable_shipping_quote'),
    false
  );
$$;

revoke all on function public.batata_live_bag_quote_feature_on() from public, anon;
grant execute on function public.batata_live_bag_quote_feature_on()
  to authenticated, service_role;

create or replace function public.batata_live_bag_composition_hash(p_composition jsonb)
returns text
language sql
immutable
as $$
  select md5(coalesce(p_composition::text, ''));
$$;

-- Buyer requests shipping total for current bag composition.
create or replace function public.batata_live_bag_request_shipping_quote(
  p_live_id uuid,
  p_composition jsonb,
  p_idempotency_key text default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_uid uuid := auth.uid();
  v_seller uuid;
  v_hash text;
  v_existing uuid;
  v_id uuid;
  v_version int;
begin
  if not public.batata_live_bag_quote_feature_on() then
    return jsonb_build_object('ok', false, 'error', 'feature_disabled');
  end if;
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'auth_required');
  end if;
  if p_live_id is null or p_composition is null or jsonb_typeof(p_composition) <> 'array'
     or jsonb_array_length(p_composition) < 1 then
    return jsonb_build_object('ok', false, 'error', 'invalid_composition');
  end if;

  select l.seller_id into v_seller from public.lives l where l.id = p_live_id;
  if v_seller is null then
    return jsonb_build_object('ok', false, 'error', 'live_not_found');
  end if;
  if v_seller = v_uid then
    return jsonb_build_object('ok', false, 'error', 'seller_cannot_quote_own_bag');
  end if;

  if p_idempotency_key is not null and length(trim(p_idempotency_key)) > 0 then
    select id into v_existing
    from public.live_bag_shipping_quotes
    where buyer_id = v_uid
      and request_idempotency_key = trim(p_idempotency_key)
    limit 1;
    if v_existing is not null then
      return jsonb_build_object('ok', true, 'quote_id', v_existing, 'idempotent', true);
    end if;
  end if;

  v_hash := public.batata_live_bag_composition_hash(p_composition);

  -- Invalidate prior active quotes for this live+buyer (no contradictory confirms)
  update public.live_bag_shipping_quotes
  set status = 'stale',
      stale_at = now(),
      updated_at = now()
  where live_id = p_live_id
    and buyer_id = v_uid
    and status in ('pending', 'confirmed');

  select coalesce(max(version), 0) + 1 into v_version
  from public.live_bag_shipping_quotes
  where live_id = p_live_id and buyer_id = v_uid;

  insert into public.live_bag_shipping_quotes (
    live_id, buyer_id, seller_id, composition_hash, composition_json,
    status, version, request_idempotency_key
  ) values (
    p_live_id, v_uid, v_seller, v_hash, p_composition,
    'pending', v_version, nullif(trim(coalesce(p_idempotency_key, '')), '')
  )
  returning id into v_id;

  return jsonb_build_object(
    'ok', true,
    'quote_id', v_id,
    'status', 'pending',
    'version', v_version,
    'composition_hash', v_hash
  );
end;
$function$;

revoke all on function public.batata_live_bag_request_shipping_quote(uuid, jsonb, text)
  from public, anon;
grant execute on function public.batata_live_bag_request_shipping_quote(uuid, jsonb, text)
  to authenticated, service_role;

-- Seller confirms shipping for the CURRENT composition only.
create or replace function public.batata_live_bag_confirm_shipping_quote(
  p_quote_id uuid,
  p_shipping_cents int,
  p_shipping_modality text,
  p_composition_hash text,
  p_shipping_weight_kg numeric default null,
  p_idempotency_key text default null,
  p_seller_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_uid uuid := auth.uid();
  v_q public.live_bag_shipping_quotes%rowtype;
  v_mod text;
begin
  if not public.batata_live_bag_quote_feature_on() then
    return jsonb_build_object('ok', false, 'error', 'feature_disabled');
  end if;
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'auth_required');
  end if;

  select * into v_q from public.live_bag_shipping_quotes where id = p_quote_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  if v_q.seller_id is distinct from v_uid and not public.batata_is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;
  if v_q.status = 'stale' then
    return jsonb_build_object('ok', false, 'error', 'composition_stale');
  end if;
  if v_q.status = 'expired' or v_q.expires_at < now() then
    update public.live_bag_shipping_quotes
      set status = 'expired', updated_at = now()
      where id = p_quote_id and status <> 'expired';
    return jsonb_build_object('ok', false, 'error', 'expired');
  end if;
  if v_q.status <> 'pending' and v_q.status <> 'confirmed' then
    return jsonb_build_object('ok', false, 'error', 'invalid_status', 'status', v_q.status);
  end if;

  -- Reject confirming an obsolete composition the seller still has open
  if trim(coalesce(p_composition_hash, '')) is distinct from v_q.composition_hash then
    return jsonb_build_object(
      'ok', false,
      'error', 'composition_mismatch',
      'expected_hash', v_q.composition_hash
    );
  end if;

  if p_idempotency_key is not null
     and v_q.confirm_idempotency_key is not null
     and trim(p_idempotency_key) = v_q.confirm_idempotency_key
     and v_q.status = 'confirmed' then
    return jsonb_build_object('ok', true, 'quote_id', v_q.id, 'idempotent', true,
      'shipping_cents', v_q.shipping_cents);
  end if;

  v_mod := lower(trim(coalesce(p_shipping_modality, '')));
  if v_mod not in ('shop_to_shop', 'shop_to_home', 'hand') then
    return jsonb_build_object('ok', false, 'error', 'invalid_modality');
  end if;
  if v_mod = 'hand' then
    p_shipping_cents := 0;
  elsif p_shipping_cents is null or p_shipping_cents < 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_shipping_cents');
  end if;

  update public.live_bag_shipping_quotes
  set status = 'confirmed',
      shipping_cents = p_shipping_cents,
      shipping_modality = v_mod,
      shipping_weight_kg = p_shipping_weight_kg,
      confirm_idempotency_key = nullif(trim(coalesce(p_idempotency_key, '')), ''),
      seller_note = nullif(trim(coalesce(p_seller_note, '')), ''),
      confirmed_at = now(),
      updated_at = now()
  where id = p_quote_id;

  return jsonb_build_object(
    'ok', true,
    'quote_id', p_quote_id,
    'status', 'confirmed',
    'shipping_cents', p_shipping_cents,
    'shipping_modality', v_mod,
    'composition_hash', v_q.composition_hash,
    'version', v_q.version
  );
end;
$function$;

revoke all on function public.batata_live_bag_confirm_shipping_quote(uuid, int, text, text, numeric, text, text)
  from public, anon;
grant execute on function public.batata_live_bag_confirm_shipping_quote(uuid, int, text, text, numeric, text, text)
  to authenticated, service_role;

-- Buyer marks quotes stale when bag composition changes (edit always allowed).
create or replace function public.batata_live_bag_invalidate_shipping_quotes(
  p_live_id uuid,
  p_composition jsonb default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_uid uuid := auth.uid();
  v_hash text;
  v_n int;
begin
  if not public.batata_live_bag_quote_feature_on() then
    return jsonb_build_object('ok', false, 'error', 'feature_disabled');
  end if;
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'auth_required');
  end if;

  v_hash := case
    when p_composition is null then null
    else public.batata_live_bag_composition_hash(p_composition)
  end;

  update public.live_bag_shipping_quotes
  set status = 'stale',
      stale_at = now(),
      updated_at = now()
  where live_id = p_live_id
    and buyer_id = v_uid
    and status in ('pending', 'confirmed')
    and (v_hash is null or composition_hash is distinct from v_hash);

  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', true, 'stale_count', v_n);
end;
$function$;

revoke all on function public.batata_live_bag_invalidate_shipping_quotes(uuid, jsonb)
  from public, anon;
grant execute on function public.batata_live_bag_invalidate_shipping_quotes(uuid, jsonb)
  to authenticated, service_role;

-- Checkout gate: only a confirmed quote matching composition may be used.
create or replace function public.batata_live_bag_quote_checkout_gate(
  p_quote_id uuid,
  p_composition_hash text,
  p_expected_shipping_cents int
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_uid uuid := auth.uid();
  v_q public.live_bag_shipping_quotes%rowtype;
begin
  if not public.batata_live_bag_quote_feature_on() then
    return jsonb_build_object('ok', false, 'error', 'feature_disabled');
  end if;
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'auth_required');
  end if;

  select * into v_q from public.live_bag_shipping_quotes where id = p_quote_id;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  if v_q.buyer_id is distinct from v_uid then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;
  if v_q.status <> 'confirmed' then
    return jsonb_build_object('ok', false, 'error', 'not_confirmed', 'status', v_q.status);
  end if;
  if v_q.expires_at < now() then
    return jsonb_build_object('ok', false, 'error', 'expired');
  end if;
  if trim(coalesce(p_composition_hash, '')) is distinct from v_q.composition_hash then
    return jsonb_build_object('ok', false, 'error', 'composition_mismatch');
  end if;
  if p_expected_shipping_cents is distinct from v_q.shipping_cents then
    return jsonb_build_object(
      'ok', false,
      'error', 'shipping_tamper',
      'server_shipping_cents', v_q.shipping_cents
    );
  end if;

  return jsonb_build_object(
    'ok', true,
    'quote_id', v_q.id,
    'shipping_cents', v_q.shipping_cents,
    'shipping_modality', v_q.shipping_modality,
    'composition_hash', v_q.composition_hash,
    'version', v_q.version
  );
end;
$function$;

revoke all on function public.batata_live_bag_quote_checkout_gate(uuid, text, int)
  from public, anon;
grant execute on function public.batata_live_bag_quote_checkout_gate(uuid, text, int)
  to authenticated, service_role;
