-- Mission 282 / F-A1-281-003 + F-A1-281-004
-- FORCE RLS on chat_messages; tighten guest session mint caps.
-- BATATA: no auth weaken; RPC signature unchanged.

BEGIN;

ALTER TABLE public.chat_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chat_messages FORCE ROW LEVEL SECURITY;

COMMENT ON TABLE public.chat_messages IS
  '282 F-A1-281-003: FORCE RLS (defense-in-depth; IDOR already empty).';

CREATE OR REPLACE FUNCTION public.batata_commerce_guest_session_create(p_ttl_seconds integer DEFAULT 86400)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_id uuid := gen_random_uuid();
  v_token text;
  v_hash text;
  v_ttl int := least(greatest(coalesce(p_ttl_seconds, 86400), 900), 86400);
  v_exp timestamptz;
  v_recent int := 0;
  v_ip_recent int := 0;
  v_headers text;
  v_ip text := null;
  -- 282: global 16/10min (was 32); per-IP 5/10min (was 10)
  v_global_cap int := 16;
  v_ip_cap int := 5;
begin
  begin
    v_headers := current_setting('request.headers', true);
  exception when others then
    v_headers := null;
  end;

  if v_headers is not null and length(v_headers) > 2 then
    begin
      v_ip := nullif(
        lower(trim(split_part(
          coalesce(
            (v_headers::json ->> 'x-forwarded-for'),
            (v_headers::json ->> 'cf-connecting-ip'),
            (v_headers::json ->> 'x-real-ip'),
            ''
          ),
          ',',
          1
        ))),
        ''
      );
      if v_ip is not null then
        v_ip := left(v_ip, 64);
      end if;
    exception when others then
      v_ip := null;
    end;
  end if;

  select count(*)::int into v_recent
  from public.commerce_guest_sessions g
  where g.created_at > timezone('utc', now()) - interval '10 minutes';

  if v_recent >= v_global_cap then
    return jsonb_build_object('ok', false, 'error', 'guest_session_rate_limited', 'scope', 'global');
  end if;

  if v_ip is not null then
    select count(*)::int into v_ip_recent
    from public.commerce_guest_sessions g
    where g.created_at > timezone('utc', now()) - interval '10 minutes'
      and g.client_ip = v_ip;
    if v_ip_recent >= v_ip_cap then
      return jsonb_build_object('ok', false, 'error', 'guest_session_rate_limited', 'scope', 'ip');
    end if;
  end if;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  v_hash := encode(extensions.digest(v_token, 'sha256'), 'hex');
  v_exp := timezone('utc', now()) + make_interval(secs => v_ttl);

  insert into public.commerce_guest_sessions (id, token_hash, expires_at, client_ip)
  values (v_id, v_hash, v_exp, v_ip);

  return jsonb_build_object(
    'ok', true,
    'guest_session_id', v_id,
    'guest_token', v_token,
    'expires_at', v_exp,
    'ip_bound', (v_ip is not null)
  );
end;
$function$;

COMMENT ON FUNCTION public.batata_commerce_guest_session_create(integer) IS
  '282 F-A1-281-004: global 16/10min + per-IP 5/10min when request.headers IP present.';

NOTIFY pgrst, 'reload schema';

COMMIT;
