-- C1: restore ensure_dm_chat service_only (phase7);
-- gate ensure_ref_history to seller JWT or service_role; drop anon on draft live.

begin;

revoke all on function public.batata_commerce_ensure_dm_chat(uuid, uuid, uuid)
  from public, anon, authenticated;
grant execute on function public.batata_commerce_ensure_dm_chat(uuid, uuid, uuid)
  to service_role;

create or replace function public.batata_ensure_ref_history(
  p_seller_id uuid,
  p_history_id uuid,
  p_ref_code text,
  p_title text default null,
  p_photo_url text default null,
  p_action text default 'history_continued'
)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_norm text;
  v_ref text;
  v_role text := coalesce(auth.role(), '');
begin
  if v_role is distinct from 'service_role' then
    if auth.uid() is null or auth.uid() is distinct from p_seller_id then
      raise exception 'not_allowed' using errcode = '42501';
    end if;
  end if;

  v_ref := trim(coalesce(p_ref_code, ''));
  v_norm := public.batata_normalize_ref(v_ref);
  if p_history_id is null or p_seller_id is null or v_norm = '' then
    return;
  end if;

  insert into public.ref_histories (
    id, seller_id, ref_code_normalized, ref_code_display,
    display_title, display_photo_url, status, updated_at
  )
  values (
    p_history_id,
    p_seller_id,
    v_norm,
    v_ref,
    nullif(trim(p_title), ''),
    nullif(trim(p_photo_url), ''),
    'active',
    now()
  )
  on conflict (id) do update
  set
    ref_code_display = excluded.ref_code_display,
    display_title = coalesce(excluded.display_title, ref_histories.display_title),
    display_photo_url = coalesce(excluded.display_photo_url, ref_histories.display_photo_url),
    updated_at = now()
  where ref_histories.status = 'active';

  perform public.batata_ref_history_audit(
    p_history_id, p_seller_id, p_action, null,
    jsonb_build_object('ref_code', v_ref)
  );
end;
$function$;

revoke all on function public.batata_ensure_ref_history(uuid, uuid, text, text, text, text)
  from public, anon;
grant execute on function public.batata_ensure_ref_history(uuid, uuid, text, text, text, text)
  to authenticated, service_role;

revoke all on function public.batata_ensure_draft_live(uuid)
  from public, anon;
grant execute on function public.batata_ensure_draft_live(uuid)
  to authenticated, service_role;

commit;
