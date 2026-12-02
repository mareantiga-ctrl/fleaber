-- C1-289.1.2 — Reject reserved/invalid email TLDs before Auth SMTP
-- Root cause: signup/recover to @fleaber.test (no MX / reserved TLD) → Auth 500
-- "Error sending confirmation email". Real domains (gmail, outlook, fleaber.pt) OK.
-- BATATA: password policy untouched; Stripe/DPD untouched; mailer templates untouched.

insert into public.signup_denied_email_domains (domain, reason) values
  ('fleaber.test', 'reserved_tld_no_mx')
on conflict (domain) do update
  set reason = excluded.reason;

create or replace function public.signup_guard_simulate(p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_email text := lower(trim(coalesce(p->>'email', '')));
  v_ip text := nullif(trim(coalesce(p->>'ip', '')), '');
  v_device_id text := nullif(trim(coalesce(p->>'device_id', '')), '');
  v_form_ms int := coalesce((p->>'form_ms')::int, 999999);
  v_honeypot text := coalesce(p->>'hp', '');
  v_challenge_token text := nullif(trim(coalesce(p->>'challenge_token', '')), '');
  v_dry_run boolean := coalesce((p->>'dry_run')::boolean, true);
  v_email_domain text;
  v_tld text;
  v_amen_daily int := public._signup_cfg('amen_daily_smtp', 500);
  v_soft_ip int := public._signup_cfg('soft_ip_per_hour', 30);
  v_device_day int := public._signup_cfg('device_per_day', 8);
  v_email_hour int := public._signup_cfg('email_per_hour', 5);
  v_min_form int := public._signup_cfg('min_form_ms', 1200);
  v_day_start timestamptz := date_trunc('day', timezone('Europe/Lisbon', now())) at time zone 'Europe/Lisbon';
  v_hour_ago timestamptz := now() - interval '1 hour';
  v_users_today int;
  v_ip_hour int := 0;
  v_device_today int := 0;
  v_email_hour_cnt int := 0;
  v_need_challenge boolean := false;
  v_tok_ok boolean := false;
begin
  if v_email = '' or position('@' in v_email) = 0 then
    return jsonb_build_object('ok', false, 'reason', 'invalid_email', 'need_challenge', false);
  end if;
  v_email_domain := split_part(v_email, '@', 2);
  v_tld := lower(split_part(v_email_domain, '.', -1));

  -- IANA reserved / test TLDs — Amen SMTP fails → Auth 500 unexpected_failure
  if v_tld in ('test', 'invalid', 'localhost', 'local') then
    return jsonb_build_object('ok', false, 'reason', 'denied_domain', 'need_challenge', false);
  end if;

  if v_honeypot <> '' then
    return jsonb_build_object('ok', false, 'reason', 'bot_honeypot', 'need_challenge', false);
  end if;

  if v_form_ms < v_min_form then
    return jsonb_build_object('ok', false, 'reason', 'bot_too_fast', 'need_challenge', false);
  end if;

  if exists (
    select 1 from public.signup_denied_email_domains d
    where lower(d.domain) = lower(v_email_domain)
  ) then
    return jsonb_build_object('ok', false, 'reason', 'denied_domain', 'need_challenge', false);
  end if;

  select count(*)::int into v_users_today
  from auth.users u
  where u.created_at >= v_day_start
    and coalesce(u.email, '') <> '';

  if v_users_today >= v_amen_daily then
    return jsonb_build_object(
      'ok', false,
      'reason', 'daily_smtp_budget',
      'need_challenge', false,
      'users_today', v_users_today,
      'amen_daily', v_amen_daily
    );
  end if;

  if v_email <> '' then
    select count(*)::int into v_email_hour_cnt
    from public.signup_attempt_log l
    where l.email_norm = v_email
      and l.created_at >= v_hour_ago
      and l.outcome = 'allow';
    if v_email_hour_cnt >= v_email_hour then
      return jsonb_build_object('ok', false, 'reason', 'email_rate', 'need_challenge', false);
    end if;
  end if;

  if v_device_id is not null then
    select count(*)::int into v_device_today
    from public.signup_attempt_log l
    where l.device_id = v_device_id
      and l.created_at >= v_day_start
      and l.outcome = 'allow';
    if v_device_today >= v_device_day then
      return jsonb_build_object('ok', false, 'reason', 'device_rate', 'need_challenge', false);
    end if;
  end if;

  if v_ip is not null then
    select count(*)::int into v_ip_hour
    from public.signup_attempt_log l
    where l.ip_text = v_ip
      and l.created_at >= v_hour_ago
      and l.outcome = 'allow';
    if v_ip_hour >= v_soft_ip then
      v_need_challenge := true;
      if v_challenge_token is null then
        return jsonb_build_object(
          'ok', false,
          'reason', 'challenge_required',
          'need_challenge', true,
          'ip_hour', v_ip_hour,
          'soft_ip', v_soft_ip,
          'users_today', v_users_today,
          'amen_daily', v_amen_daily,
          'remaining_today', greatest(v_amen_daily - v_users_today, 0)
        );
      end if;
      select exists (
        select 1 from public.signup_challenges c
        where c.token_hash = public._signup_sha256(v_challenge_token)
          and c.consumed_at is not null
          and c.consumed_at > now() - interval '15 minutes'
      ) into v_tok_ok;
      if not v_tok_ok then
        return jsonb_build_object(
          'ok', false,
          'reason', 'challenge_invalid',
          'need_challenge', true
        );
      end if;
    end if;
  end if;

  if not v_dry_run then
    insert into public.signup_attempt_log (
      email_norm, email_hash, ip_text, device_id, outcome, reason, required_challenge
    ) values (
      v_email,
      public._signup_sha256(v_email),
      v_ip,
      v_device_id,
      'allow',
      'ok',
      v_need_challenge
    );
  end if;

  return jsonb_build_object(
    'ok', true,
    'reason', 'ok',
    'need_challenge', v_need_challenge,
    'users_today', v_users_today,
    'amen_daily', v_amen_daily,
    'remaining_today', greatest(v_amen_daily - v_users_today, 0),
    'ip_hour', v_ip_hour,
    'soft_ip', v_soft_ip,
    'device_today', v_device_today,
    'email_hour', v_email_hour_cnt
  );
end;
$$;

comment on function public.signup_guard_simulate(jsonb) is
  'Pré-check registo. 289.1.2: rejeita TLDs reservados (test/invalid/localhost/local) para evitar Auth 500 SMTP.';

revoke all on function public.signup_guard_simulate(jsonb) from public;
grant execute on function public.signup_guard_simulate(jsonb) to anon, authenticated, service_role, supabase_auth_admin;
