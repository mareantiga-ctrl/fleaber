-- Mission 270 / 269-P0-REVOKE
-- Bug: forbid check skipped when auth.uid() IS NULL (anon), so publishable anon JWT
-- could insert into batata_private_object_revoked (probe path x/y).
-- Fix: require service_role OR authenticated owner of order_disputes|order_proofs path.
-- Also revoke PUBLIC/anon EXECUTE (grants had regressado).

begin;

create or replace function public.batata_revoke_private_object(p_path text)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_uid uuid := auth.uid();
  v_path text := trim(coalesce(p_path, ''));
  v_role text := coalesce(auth.role(), '');
begin
  if v_path = '' then
    return false;
  end if;
  v_path := regexp_replace(v_path, '^/+', '');
  v_path := regexp_replace(v_path, '^fleaber_private/', '');

  -- service_role: full (Edge/storage lifecycle)
  if v_role = 'service_role' then
    null;
  elsif v_uid is null then
    -- anon / missing JWT must never revoke
    raise exception 'revoke_forbidden' using errcode = '42501';
  elsif v_path like ('order_disputes/' || v_uid::text || '/%')
     or v_path like ('order_proofs/' || v_uid::text || '/%') then
    null;
  else
    raise exception 'revoke_forbidden' using errcode = '42501';
  end if;

  insert into public.batata_private_object_revoked (object_path, revoked_by)
  values (v_path, v_uid)
  on conflict (object_path) do update
    set revoked_at = now(),
        revoked_by = coalesce(excluded.revoked_by, public.batata_private_object_revoked.revoked_by);
  return true;
end;
$function$;

revoke all on function public.batata_revoke_private_object(text)
  from public, anon;
grant execute on function public.batata_revoke_private_object(text)
  to authenticated, service_role;

-- Defense: clients must not INSERT directly into revoke registry
revoke insert, update, delete on table public.batata_private_object_revoked
  from public, anon, authenticated;
grant select on table public.batata_private_object_revoked
  to authenticated;
grant all on table public.batata_private_object_revoked
  to service_role;

-- Hygiene: known Mission 269B probe artifact (path x/y, revoked_by null @ 2026-11-19)
delete from public.batata_private_object_revoked
where object_path = 'x/y'
  and revoked_by is null
  and revoked_at >= '2026-11-19 08:00:00+00'
  and revoked_at < '2026-11-19 09:00:00+00';

notify pgrst, 'reload schema';

commit;
