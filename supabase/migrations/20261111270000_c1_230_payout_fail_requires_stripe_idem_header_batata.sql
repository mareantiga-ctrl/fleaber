-- ZIP230 — evidência payout_fail exige header Idempotency-Key Stripe matched.
-- PREPARADO; NÃO aplicar em PROD (STOP SEM GO).
-- Copiar dados da tentativa para o payload NÃO basta.

create or replace function public.batata_stripe_payout_fail_evidence_ok(
  p_idempotency_key text
)
returns boolean
language plpgsql
stable
security definer
set search_path to 'public'
as $function$
declare
  v_key text := nullif(trim(coalesce(p_idempotency_key, '')), '');
  v_payload jsonb;
  v_req text;
  v_fleaber text;
  v_stripe_idem text;
  v_header text;
  v_dest text;
  v_amount integer;
begin
  if v_key is null then
    return false;
  end if;

  select v.payload into v_payload
  from public.batata_stripe_verified_ops v
  where v.op_kind = 'payout_fail'
    and v.stripe_object_id = 'fail:' || v_key
    and v.payout_idempotency_key is not distinct from v_key
  order by v.verified_at desc
  limit 1;

  if not found then
    return false;
  end if;

  if coalesce((v_payload->>'stripe_evidence_verified')::boolean, false) is not true then
    return false;
  end if;
  if coalesce((v_payload->>'search_complete')::boolean, false) is not true then
    return false;
  end if;
  -- Prova de ligação à operação Stripe (não só boolean + campos da app).
  if coalesce((v_payload->>'stripe_idempotency_header_matched')::boolean, false)
     is not true
  then
    return false;
  end if;

  if nullif(trim(coalesce(v_payload->>'stripe_error_type', '')), '') is null then
    return false;
  end if;
  if nullif(trim(coalesce(v_payload->>'stripe_error_code', '')), '') is null then
    return false;
  end if;

  v_req := nullif(trim(coalesce(v_payload->>'stripe_request_id', '')), '');
  if v_req is null or v_req !~ '^req_[A-Za-z0-9]+' then
    return false;
  end if;

  v_fleaber := nullif(trim(coalesce(v_payload->>'fleaber_payout_key', '')), '');
  if v_fleaber is null or v_fleaber is distinct from v_key then
    return false;
  end if;

  v_stripe_idem := nullif(trim(coalesce(v_payload->>'stripe_idempotency_key', '')), '');
  if v_stripe_idem is null or v_stripe_idem is distinct from ('fleaber_wd_' || v_key) then
    return false;
  end if;

  v_header := nullif(trim(coalesce(v_payload->>'stripe_idempotency_header', '')), '');
  if v_header is null or v_header is distinct from v_stripe_idem then
    return false;
  end if;

  v_dest := nullif(trim(coalesce(v_payload->>'destination_account_id', '')), '');
  if v_dest is null or length(v_dest) < 3 then
    return false;
  end if;

  begin
    v_amount := (v_payload->>'amount_cents')::integer;
  exception when others then
    return false;
  end;
  if v_amount is null or v_amount <= 0 then
    return false;
  end if;

  return true;
end;
$function$;

revoke all on function public.batata_stripe_payout_fail_evidence_ok(text)
  from public, anon, authenticated;
grant execute on function public.batata_stripe_payout_fail_evidence_ok(text)
  to service_role;

notify pgrst, 'reload schema';
