-- Mission 265 — bind live_bag shipping quote to checkout attempt (authoritative).
-- Flag stays OFF: claim returns feature_disabled / skipped until owner+C3 GO.
-- When quote_id is presented to create-payment-intent, Edge MUST call claim.

alter table public.live_bag_shipping_quotes
  add column if not exists checkout_attempt_id uuid,
  add column if not exists payment_bound_at timestamptz;

create index if not exists live_bag_shipping_quotes_attempt_idx
  on public.live_bag_shipping_quotes (checkout_attempt_id)
  where checkout_attempt_id is not null;

-- Atomic claim: validates parties, composition, modality, shipping, expiry;
-- binds attempt; rejects stale/reuse. Safe no-op path when feature OFF.
create or replace function public.batata_live_bag_claim_quote_for_checkout(
  p_quote_id uuid,
  p_composition jsonb,
  p_expected_shipping_cents int,
  p_shipping_modality text,
  p_checkout_attempt_id uuid default null,
  p_live_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_uid uuid := auth.uid();
  v_q public.live_bag_shipping_quotes%rowtype;
  v_hash text;
  v_mod text;
begin
  if not public.batata_live_bag_quote_feature_on() then
    return jsonb_build_object(
      'ok', true,
      'skipped', true,
      'reason', 'feature_disabled'
    );
  end if;

  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'auth_required');
  end if;
  if p_quote_id is null then
    return jsonb_build_object('ok', false, 'error', 'missing_quote');
  end if;
  if p_composition is null or jsonb_typeof(p_composition) <> 'array' then
    return jsonb_build_object('ok', false, 'error', 'invalid_composition');
  end if;

  select * into v_q
  from public.live_bag_shipping_quotes
  where id = p_quote_id
  for update;

  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  if v_q.buyer_id is distinct from v_uid then
    return jsonb_build_object('ok', false, 'error', 'forbidden_buyer');
  end if;
  if p_live_id is not null and v_q.live_id is distinct from p_live_id then
    return jsonb_build_object('ok', false, 'error', 'live_mismatch');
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
  if v_q.status <> 'confirmed' then
    return jsonb_build_object('ok', false, 'error', 'not_confirmed', 'status', v_q.status);
  end if;

  -- Already bound to another attempt → reject reuse
  if v_q.checkout_attempt_id is not null
     and p_checkout_attempt_id is not null
     and v_q.checkout_attempt_id is distinct from p_checkout_attempt_id then
    return jsonb_build_object(
      'ok', false,
      'error', 'quote_already_bound',
      'bound_attempt', v_q.checkout_attempt_id
    );
  end if;

  v_hash := public.batata_live_bag_composition_hash(p_composition);
  if v_hash is distinct from v_q.composition_hash then
    update public.live_bag_shipping_quotes
      set status = 'stale', stale_at = now(), updated_at = now()
      where id = p_quote_id and status = 'confirmed';
    return jsonb_build_object(
      'ok', false,
      'error', 'composition_mismatch',
      'expected_hash', v_q.composition_hash
    );
  end if;

  v_mod := lower(trim(coalesce(p_shipping_modality, '')));
  if v_mod = '' then
    v_mod := lower(trim(coalesce(v_q.shipping_modality, '')));
  end if;
  if v_mod is distinct from lower(trim(coalesce(v_q.shipping_modality, ''))) then
    return jsonb_build_object(
      'ok', false,
      'error', 'modality_mismatch',
      'expected_modality', v_q.shipping_modality
    );
  end if;

  if p_expected_shipping_cents is distinct from v_q.shipping_cents then
    return jsonb_build_object(
      'ok', false,
      'error', 'shipping_tamper',
      'server_shipping_cents', v_q.shipping_cents
    );
  end if;

  update public.live_bag_shipping_quotes
  set checkout_attempt_id = coalesce(p_checkout_attempt_id, checkout_attempt_id),
      payment_bound_at = coalesce(payment_bound_at, now()),
      updated_at = now()
  where id = p_quote_id;

  return jsonb_build_object(
    'ok', true,
    'quote_id', v_q.id,
    'shipping_cents', v_q.shipping_cents,
    'shipping_modality', v_q.shipping_modality,
    'composition_hash', v_q.composition_hash,
    'version', v_q.version,
    'seller_id', v_q.seller_id,
    'buyer_id', v_q.buyer_id,
    'live_id', v_q.live_id,
    'checkout_attempt_id', coalesce(p_checkout_attempt_id, v_q.checkout_attempt_id)
  );
end;
$function$;

revoke all on function public.batata_live_bag_claim_quote_for_checkout(uuid, jsonb, int, text, uuid, uuid)
  from public, anon;
grant execute on function public.batata_live_bag_claim_quote_for_checkout(uuid, jsonb, int, text, uuid, uuid)
  to authenticated, service_role;

comment on function public.batata_live_bag_claim_quote_for_checkout(uuid, jsonb, int, text, uuid, uuid) is
  '265: authoritative live-bag quote claim before payment; feature flag gated.';

-- Keep legacy gate as thin wrapper for older clients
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
  v_q public.live_bag_shipping_quotes%rowtype;
  v_uid uuid := auth.uid();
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
