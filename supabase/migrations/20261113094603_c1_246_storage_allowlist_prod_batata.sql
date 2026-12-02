-- C1 ZIP 246 / D10 F001
-- Root: dispute proof URL allowlist hardcoded to staging only.
-- Fix: accept PROD + staging hosts; keep path/ownership checks.

create or replace function public.batata_storage_url_host_ok(p_url text)
returns boolean
language sql
immutable
as $$
  select
    coalesce(p_url, '') <> ''
    and (
      p_url like 'https://bpmpkzwnrbmuqnhgdscf.supabase.co/storage/%'
      or p_url like 'https://fxdknzrqjenzqcvnwqqq.supabase.co/storage/%'
    );
$$;

comment on function public.batata_storage_url_host_ok(text) is
  'ZIP246/D10-F001: storage URL allowlist PROD+staging';

grant execute on function public.batata_storage_url_host_ok(text)
  to anon, authenticated, service_role;

create or replace function public.batata_dispute_proof_url_ok(
  p_url text,
  p_buyer uuid,
  p_oid uuid
)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_url text := public.batata_storage_url_path_canonical(coalesce(p_url, ''));
  v_after_host text;
  v_needle text;
  v_path text;
begin
  if v_url = '' then
    return true;
  end if;
  if p_buyer is null or p_oid is null then
    return false;
  end if;
  v_after_host := regexp_replace(v_url, '^https://[^/?#]+', '');
  if position('//' in v_after_host) > 0 then
    return false;
  end if;
  if v_url like 'javascript:%' or v_url like 'data:%' or v_url like '%..%'
     or position('%2e%2e' in v_url) > 0
     or v_url like '%/object/public/%' then
    return false;
  end if;
  -- ZIP246: PROD + staging (was staging-only → D10-F001)
  if not public.batata_storage_url_host_ok(v_url) then
    return false;
  end if;
  if v_url not like '%/object/sign/fleaber_private/%'
     and v_url not like '%/object/authenticated/fleaber_private/%' then
    return false;
  end if;
  v_needle := 'fleaber_private/order_disputes/' || p_buyer::text || '/' || p_oid::text || '/';
  if v_url !~ (v_needle || '[^/]+$') then
    return false;
  end if;

  v_path := substring(v_url from 'fleaber_private/(order_disputes/[^?]+)');
  if v_path is not null and exists (
    select 1 from public.batata_private_object_revoked r
    where r.object_path = v_path
       or r.object_path = regexp_replace(v_path, '/$', '')
  ) then
    return false;
  end if;

  return true;
end;
$$;

revoke all on function public.batata_dispute_proof_url_ok(text, uuid, uuid) from public, anon;
grant execute on function public.batata_dispute_proof_url_ok(text, uuid, uuid)
  to authenticated, service_role;

notify pgrst, 'reload schema';
