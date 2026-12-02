-- Mission 270 / P1-ANON-COL-lives.stream_key
-- Defense: ensure anon cannot SELECT stream keys; strip client INSERT/UPDATE on
-- stream_key columns (writes via service_role / SECDEF only).

begin;

revoke select on table public.lives from anon;
-- Column-level: restore anon SELECT on non-sensitive columns via table grant used by app
-- Prefer explicit column revoke for secrets:
revoke select (stream_key, mux_stream_key) on table public.lives from anon, authenticated;
revoke insert (stream_key, mux_stream_key) on table public.lives from anon, authenticated;
revoke update (stream_key, mux_stream_key) on table public.lives from anon, authenticated;

-- Anon still needs SELECT on public feed columns (RLS + hub views). Re-grant table SELECT
-- then immediately revoke secret columns again (Postgres column priv model).
grant select on table public.lives to anon, authenticated;
revoke select (stream_key, mux_stream_key) on table public.lives from anon, authenticated;

grant all (stream_key, mux_stream_key) on table public.lives to service_role;

notify pgrst, 'reload schema';

commit;
