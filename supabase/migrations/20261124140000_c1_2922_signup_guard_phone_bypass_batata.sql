-- C1 292.2 — Signup guard must not block Auth phone flows (OTP / phoneChange).
-- Causa do 403 «Não foi possível criar a conta neste momento.» em /auth/v1/otp phone:
-- hook_fleaber_signup_guard → signup_guard_simulate(email='') → reason invalid_email → mensagem genérica.
-- Produto Fleaber usa phoneChange após email (PhoneVerificationService), mas o hook before-user-created
-- também corre em create-by-phone. Amen/SMTP budget só aplica a email.

create or replace function public.hook_fleaber_signup_guard(event jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  email text := lower(trim(coalesce(event->'user'->>'email', '')));
  phone text := nullif(trim(coalesce(
    event->'user'->>'phone',
    event->'user'->>'new_phone',
    ''
  )), '');
  ip text := nullif(trim(coalesce(event->'metadata'->>'ip_address', '')), '');
  meta jsonb := coalesce(event->'user'->'user_metadata', '{}'::jsonb);
  device_id text := nullif(trim(coalesce(meta->>'device_id', '')), '');
  form_ms int := coalesce((meta->>'form_ms')::int, 999999);
  honeypot text := coalesce(meta->>'hp', '');
  challenge_token text := nullif(trim(coalesce(meta->>'challenge_token', '')), '');
  sim jsonb;
  reason text;
begin
  -- Fluxo telefone (sem email): não aplicar guard Amen/SMTP/email.
  -- SMS continua sujeito ao Send SMS Hook + OPS_SMS_SEND_ENABLED + BulkGate.
  if (email = '' or position('@' in email) = 0) and phone is not null then
    insert into public.signup_attempt_log (
      email_norm, email_hash, ip_text, device_id, outcome, reason, required_challenge
    ) values (
      null,
      public._signup_sha256(phone),
      ip,
      device_id,
      'allow',
      'phone_flow_bypass',
      false
    );
    return '{}'::jsonb;
  end if;

  sim := public.signup_guard_simulate(jsonb_build_object(
    'email', email,
    'ip', ip,
    'device_id', device_id,
    'form_ms', form_ms,
    'hp', honeypot,
    'challenge_token', challenge_token,
    'dry_run', false
  ));

  if coalesce((sim->>'ok')::boolean, false) then
    return '{}'::jsonb;
  end if;

  reason := coalesce(sim->>'reason', 'blocked');

  insert into public.signup_attempt_log (
    email_norm, email_hash, ip_text, device_id, outcome, reason, required_challenge
  ) values (
    email,
    public._signup_sha256(email),
    ip,
    device_id,
    'deny',
    reason,
    coalesce((sim->>'need_challenge')::boolean, false)
  );

  return jsonb_build_object(
    'error', jsonb_build_object(
      'http_code', case when reason = 'challenge_required' then 429 else 403 end,
      'message', case reason
        when 'daily_smtp_budget' then
          'Atingimos o limite diário de novos registos. Tenta amanhã.'
        when 'email_rate' then
          'Demasiadas tentativas com este e-mail. Espera uma hora.'
        when 'device_rate' then
          'Demasiadas contas neste dispositivo hoje. Tenta amanhã.'
        when 'challenge_required' then
          'Precisamos de uma verificação rápida. Completa o desafio e tenta outra vez.'
        when 'challenge_invalid' then
          'Verificação incorrecta ou expirada. Tenta outra vez.'
        when 'denied_domain' then
          'Este domínio de e-mail não é aceite. Usa outro e-mail.'
        when 'invalid_email' then
          'E-mail inválido. Verifica o endereço e tenta outra vez.'
        when 'bot_honeypot' then
          'Não foi possível criar a conta.'
        when 'bot_too_fast' then
          'Não foi possível criar a conta. Preenche o formulário com calma.'
        else
          'Não foi possível criar a conta neste momento.'
      end
    )
  );
end;
$$;

grant execute on function public.hook_fleaber_signup_guard(jsonb) to supabase_auth_admin;
revoke execute on function public.hook_fleaber_signup_guard(jsonb) from anon, authenticated, public;

comment on function public.hook_fleaber_signup_guard(jsonb) is
  'Before-user-created: Amen/SMTP scale guard for email signup; phone-only bypass (SMS via Send SMS Hook).';
