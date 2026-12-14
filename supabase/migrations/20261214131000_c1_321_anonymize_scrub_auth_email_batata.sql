-- Mission 321 C1 / LM-01353 · LM-01354 — scrub auth.users.email on anonymize,
-- ban auth user, drop sessions. Preserves obligation-blocking path.
-- Heal only profiles with anonymized_at set that still hold a real auth email.

BEGIN;

CREATE OR REPLACE FUNCTION public.batata_anonymize_account_for_deletion(
  p_user_id uuid,
  p_source text DEFAULT 'app'::text,
  p_confirmation_code text DEFAULT NULL::text,
  p_facebook_user_id text DEFAULT NULL::text,
  p_force_pii_only boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'extensions'
AS $function$
declare
  v_obligations jsonb;
  v_blocked boolean := false;
  v_code text;
  v_status text;
  v_already boolean := false;
  v_products int := 0;
  v_lives int := 0;
  v_fav int := 0;
  v_res int := 0;
  v_email_scrub text;
  v_auth_scrubbed boolean := false;
begin
  if p_user_id is null then
    raise exception 'user_id_required' using errcode = '22023';
  end if;

  select (p.anonymized_at is not null) into v_already
  from public.profiles p
  where p.id = p_user_id;
  if not found then
    return jsonb_build_object(
      'ok', false,
      'error', 'profile_not_found',
      'user_id', p_user_id
    );
  end if;

  v_code := coalesce(
    nullif(trim(p_confirmation_code), ''),
    'DEL-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 12))
  );

  v_obligations := public.batata_account_has_active_obligations(p_user_id);
  v_blocked := coalesce((v_obligations->>'blocked')::boolean, false);

  if v_blocked and not p_force_pii_only then
    insert into public.account_deletion_requests (
      user_id, facebook_user_id, confirmation_code, source, status, block_reasons, result
    ) values (
      p_user_id,
      nullif(trim(coalesce(p_facebook_user_id, '')), ''),
      v_code,
      coalesce(nullif(trim(p_source), ''), 'app'),
      'blocked_active_obligations',
      v_obligations->'reasons',
      v_obligations
    )
    on conflict (confirmation_code) do update
      set updated_at = now(),
          status = excluded.status,
          block_reasons = excluded.block_reasons,
          result = excluded.result;

    update public.profiles
    set deletion_requested_at = coalesce(deletion_requested_at, now())
    where id = p_user_id;

    return jsonb_build_object(
      'ok', false,
      'blocked', true,
      'status', 'blocked_active_obligations',
      'confirmation_code', v_code,
      'obligations', v_obligations,
      'already_anonymized', v_already
    );
  end if;

  -- PII wipe (sempre quando não bloqueado, ou force_pii_only).
  update public.profiles
  set
    full_name = 'Conta eliminada',
    photo_url = null,
    phone = null,
    phone_verified_at = null,
    location = null,
    shipping_line1 = null,
    shipping_line2 = null,
    shipping_postal_code = null,
    shipping_city = null,
    mb_way = null,
    iban = null,
    external_payments_enabled = false,
    legal_full_name = null,
    hub_bio = null,
    handle = null,
    hub_published = false,
    vacation_mode = true,
    is_live = false,
    deletion_requested_at = coalesce(deletion_requested_at, now()),
    anonymized_at = coalesce(anonymized_at, now())
  where id = p_user_id;

  begin
    update public.products
    set list_on_marketplace = false,
        is_sold = true
    where seller_id = p_user_id
      and coalesce(list_on_marketplace, true) = true;
    get diagnostics v_products = row_count;
  exception when others then
    v_products := 0;
  end;

  begin
    update public.lives
    set is_active = false,
        status = 'ended',
        ended_at = coalesce(ended_at, now())
    where coalesce(seller_id, vendedor_id) = p_user_id
      and coalesce(is_active, false) = true;
    get diagnostics v_lives = row_count;
  exception when others then
    v_lives := 0;
  end;

  begin
    delete from public.favorites where user_id = p_user_id;
    get diagnostics v_fav = row_count;
  exception when others then
    v_fav := 0;
  end;

  -- Cancelar só holds pré-pago (não pagos).
  begin
    perform set_config('batata.allow_internal_order_cols', '1', true);
    update public.orders
    set status = 'cancelado'
    where (buyer_id = p_user_id or seller_id = p_user_id)
      and lower(trim(coalesce(status, ''))) in (
        'reserva_pendente', 'reservado', 'pendente',
        'aguarda_confirmacao', 'aguarda_pagamento'
      )
      and coalesce(amount_paid_cents, 0) = 0
      and coalesce(nullif(trim(stripe_payment_intent_id), ''), '') = '';
    get diagnostics v_res = row_count;
  exception when others then
    v_res := 0;
  end;

  begin
    update public.live_reservation_requests
    set status = 'cancelled'
    where (buyer_id = p_user_id or seller_id = p_user_id)
      and lower(trim(coalesce(status, ''))) in ('pending', 'accepted');
  exception when others then
    null;
  end;

  -- LM-01353 / LM-01354: scrub Auth email + ban + drop sessions
  v_email_scrub := 'deleted+' || replace(p_user_id::text, '-', '')
    || '@anonymized.fleaber.invalid';
  begin
    update auth.users
    set
      email = v_email_scrub,
      email_confirmed_at = null,
      phone = null,
      raw_user_meta_data =
        coalesce(raw_user_meta_data, '{}'::jsonb)
        || jsonb_build_object(
          'anonymized', true,
          'anonymized_at', timezone('utc', now())
        ),
      banned_until = greatest(
        coalesce(banned_until, '-infinity'::timestamptz),
        timezone('utc', now()) + interval '100 years'
      )
    where id = p_user_id;
    v_auth_scrubbed := found;

    delete from auth.sessions where user_id = p_user_id;
    delete from auth.refresh_tokens where user_id = p_user_id;
  exception when others then
    v_auth_scrubbed := false;
  end;

  v_status := case
    when v_blocked and p_force_pii_only then 'manual_review'
    else 'anonymized'
  end;

  insert into public.account_deletion_requests (
    user_id, facebook_user_id, confirmation_code, source, status, block_reasons, result
  ) values (
    p_user_id,
    nullif(trim(coalesce(p_facebook_user_id, '')), ''),
    v_code,
    coalesce(nullif(trim(p_source), ''), 'app'),
    v_status,
    case when v_blocked then v_obligations->'reasons' else null end,
    jsonb_build_object(
      'products_unlisted', v_products,
      'lives_ended', v_lives,
      'favorites_removed', v_fav,
      'prepay_orders_cancelled', v_res,
      'obligations', v_obligations,
      'already_anonymized', v_already,
      'auth_email_scrubbed', v_auth_scrubbed
    )
  )
  on conflict (confirmation_code) do update
    set updated_at = now(),
        status = excluded.status,
        result = excluded.result;

  return jsonb_build_object(
    'ok', true,
    'blocked', v_blocked,
    'status', v_status,
    'confirmation_code', v_code,
    'user_id', p_user_id,
    'products_unlisted', v_products,
    'lives_ended', v_lives,
    'favorites_removed', v_fav,
    'prepay_orders_cancelled', v_res,
    'already_anonymized', v_already,
    'auth_email_scrubbed', v_auth_scrubbed,
    'ban_auth_applied', v_auth_scrubbed,
    'ban_auth_recommended', not v_auth_scrubbed
  );
end;
$function$;

REVOKE ALL ON FUNCTION public.batata_anonymize_account_for_deletion(uuid, text, text, text, boolean)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.batata_anonymize_account_for_deletion(uuid, text, text, text, boolean)
  TO authenticated, service_role;

-- Heal anonymized profiles that still hold a real Auth email
UPDATE auth.users u
SET
  email = 'deleted+' || replace(u.id::text, '-', '') || '@anonymized.fleaber.invalid',
  email_confirmed_at = null,
  phone = null,
  raw_user_meta_data =
    coalesce(u.raw_user_meta_data, '{}'::jsonb)
    || jsonb_build_object(
      'anonymized', true,
      'anonymized_healed_at', timezone('utc', now())
    ),
  banned_until = greatest(
    coalesce(u.banned_until, '-infinity'::timestamptz),
    timezone('utc', now()) + interval '100 years'
  )
FROM public.profiles p
WHERE p.id = u.id
  AND p.anonymized_at IS NOT NULL
  AND coalesce(u.email, '') NOT ILIKE '%@anonymized.fleaber.invalid'
  AND coalesce(u.email, '') NOT ILIKE 'deleted+%';

COMMIT;
