-- C1 Mission 250 — D10-F001 residual
-- batata_dispute_proof_url_ok already uses batata_storage_url_host_ok (94603).
-- batata_orders_guard_proof_url on PROD still allowlisted staging-only (+ fleaber.pt static).
-- Align with Phase4 intent: private storage proofs on PROD|staging hosts; reject site static URLs.

create or replace function public.batata_orders_guard_proof_url()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_url text;
begin
  if v_uid is null or v_role is distinct from 'authenticated' then
    return NEW;
  end if;

  if TG_OP = 'UPDATE' and NEW.proof_url is not distinct from OLD.proof_url then
    return NEW;
  end if;

  v_url := lower(trim(coalesce(NEW.proof_url, '')));
  if v_url = '' then
    return NEW;
  end if;

  if v_url ~ '[\n\r]' then
    raise exception 'order_proof_url_denied' using errcode = '42501';
  end if;
  if v_url ~ 'https?://.+/https?://' or v_url ~ '#https?://' then
    raise exception 'order_proof_url_denied' using errcode = '42501';
  end if;
  if v_url ~ '[?&][^#]*https?://' then
    raise exception 'order_proof_url_denied' using errcode = '42501';
  end if;
  if v_url like 'javascript:%' or v_url like 'data:%' or v_url ~ '^//' then
    raise exception 'order_proof_url_denied' using errcode = '42501';
  end if;

  -- Reject marketing/static site URLs as payment proof (Phase4 / RT-F-001)
  if v_url like '%fleaber.app/static%'
     or v_url like '%fleaber.pt/static%'
     or v_url like 'https://fleaber.app/%'
     or v_url like 'https://www.fleaber.app/%'
     or v_url like 'https://fleaber.pt/%'
     or v_url like 'https://www.fleaber.pt/%' then
    raise exception 'order_proof_url_denied' using errcode = '42501';
  end if;

  -- ZIP246/250: PROD + staging storage hosts only
  if not public.batata_storage_url_host_ok(v_url) then
    raise exception 'order_proof_url_denied' using errcode = '42501';
  end if;

  if v_url not like '%/order_proofs/%' then
    raise exception 'order_proof_url_denied' using errcode = '42501';
  end if;

  if TG_OP = 'UPDATE'
     and lower(trim(coalesce(OLD.status, ''))) in (
       'pago', 'enviado', 'entregue', 'concluido'
     )
     and coalesce(OLD.proof_url, '') <> ''
     and NEW.proof_url is distinct from OLD.proof_url then
    raise exception 'order_proof_url_immutable_after_payment' using errcode = '42501';
  end if;

  return NEW;
end;
$fn$;

comment on function public.batata_orders_guard_proof_url() is
  'ZIP250/D10-F001: proof_url allowlist via batata_storage_url_host_ok (PROD+staging); reject site static';

notify pgrst, 'reload schema';
