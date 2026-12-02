-- C1-289 residual A1 guards (P3/P4) — Stripe TEST / no commercial GO.
-- Applied to PROD via patch scripts; kept here for repo history / re-apply.

-- F-A1-288-005: chat_media MIME + size limits
update storage.buckets
set
  allowed_mime_types = array[
    'image/jpeg','image/jpg','image/png','image/webp','image/heic','image/heif'
  ],
  file_size_limit = 10485760
where id = 'chat_media';

-- F-A1-288-007: revoke loose writes
do $$ begin
  revoke insert, update, delete on table public.fleaber_commissions from anon, authenticated;
exception when others then null; end $$;
do $$ begin
  revoke insert, delete on table public.orders from anon, authenticated;
exception when others then null; end $$;
do $$ begin
  revoke insert, update, delete on table public.ops_finance_quarantine from anon;
  revoke insert, delete on table public.ops_finance_quarantine from authenticated;
exception when others then null; end $$;
do $$ begin alter table public.fleaber_commissions force row level security; exception when others then null; end $$;
do $$ begin alter table public.ops_finance_quarantine force row level security; exception when others then null; end $$;
do $$ begin alter table public.commerce_checkout_attempts force row level security; exception when others then null; end $$;

-- F-A1-288-008: remove anon oracles
do $$ begin
  revoke execute on function public.batata_is_full_name_taken(text) from anon, public;
  grant execute on function public.batata_is_full_name_taken(text) to authenticated, service_role;
exception when others then null; end $$;
do $$ begin
  revoke execute on function public.batata_flag_enabled(text) from anon, public;
  grant execute on function public.batata_flag_enabled(text) to authenticated, service_role;
exception when others then null; end $$;
do $$ begin
  revoke select (livekit_room_name) on table public.lives from anon;
exception when others then null; end $$;

-- F-A1-288-012: push token length + ownership (device_push_tokens)
create or replace function public.batata_register_push_token(
  p_token text,
  p_platform text default 'android'::text,
  p_app_version text default null::text
) returns uuid
language plpgsql
security definer
set search_path to public
as $function$
declare
  v_uid uuid := auth.uid();
  v_id uuid;
  v_plat text := lower(trim(coalesce(p_platform, 'android')));
  v_token text := trim(coalesce(p_token, ''));
  v_owner uuid;
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  if v_token = '' then
    raise exception 'token_required';
  end if;
  if length(v_token) < 20 or length(v_token) > 512 then
    raise exception 'invalid_token';
  end if;
  if v_plat not in ('android', 'ios', 'web') then
    v_plat := 'android';
  end if;

  select user_id into v_owner
  from public.device_push_tokens
  where token = v_token
  limit 1;

  if v_owner is not null and v_owner is distinct from v_uid then
    raise exception 'token_owned_by_other';
  end if;

  insert into public.device_push_tokens (user_id, token, platform, app_version, last_seen_at, revoked_at)
  values (v_uid, v_token, v_plat, p_app_version, now(), null)
  on conflict (token) do update
    set user_id = excluded.user_id,
        platform = excluded.platform,
        app_version = excluded.app_version,
        last_seen_at = now(),
        revoked_at = null
  where public.device_push_tokens.user_id = v_uid
  returning id into v_id;

  if v_id is null then
    select id into v_id from public.device_push_tokens where token = v_token and user_id = v_uid;
  end if;

  return v_id;
end;
$function$;

-- F-A1-288-011 helper (begin body patched live to reject qty < 1)
create or replace function public.batata_commerce_normalize_qty(p_qty int)
returns int
language plpgsql
immutable
as $$
begin
  if p_qty is null or p_qty < 1 then
    raise exception 'invalid_quantity';
  end if;
  return p_qty;
end;
$$;
