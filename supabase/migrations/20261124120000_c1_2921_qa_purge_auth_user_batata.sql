-- C1-292.1: QA Auth cleanup — Auth Admin DELETE fails with 23503 when profiles row exists
-- (profiles_id_fkey ON DELETE NO ACTION). Safe purge only for qa*@fleaber.pt probe emails.

create or replace function public.batata_qa_purge_auth_user(p_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_email text;
  v_profile_deleted int := 0;
begin
  if coalesce(auth.role(), '') is distinct from 'service_role'
     and current_user is distinct from 'postgres' then
    raise exception 'service_role_required';
  end if;
  if p_user_id is null then
    return jsonb_build_object('ok', false, 'error', 'missing_user');
  end if;

  select email into v_email from auth.users where id = p_user_id;
  if v_email is null then
    -- still drop orphan profile if any
    delete from public.profiles where id = p_user_id;
    get diagnostics v_profile_deleted = row_count;
    return jsonb_build_object(
      'ok', true,
      'already_gone', true,
      'profile_deleted', v_profile_deleted
    );
  end if;

  -- Only fleaber.pt QA probe accounts (never real customers)
  if v_email !~* '^qa[0-9a-z._+-]+@fleaber\.pt$' then
    return jsonb_build_object('ok', false, 'error', 'not_qa_probe_email', 'email', v_email);
  end if;

  delete from public.profiles where id = p_user_id;
  get diagnostics v_profile_deleted = row_count;
  delete from auth.users where id = p_user_id;

  return jsonb_build_object(
    'ok', true,
    'purged', p_user_id,
    'email', v_email,
    'profile_deleted', v_profile_deleted
  );
exception when foreign_key_violation then
  return jsonb_build_object(
    'ok', false,
    'error', 'fk_blocks_purge',
    'message', left(SQLERRM, 180),
    'email', v_email
  );
end;
$$;

revoke all on function public.batata_qa_purge_auth_user(uuid) from public, anon, authenticated;
grant execute on function public.batata_qa_purge_auth_user(uuid) to service_role;

comment on function public.batata_qa_purge_auth_user(uuid) is
  'C1-292.1: service_role QA purge for qa*@fleaber.pt — deletes profiles then auth.users (fixes Admin DELETE 23503).';
