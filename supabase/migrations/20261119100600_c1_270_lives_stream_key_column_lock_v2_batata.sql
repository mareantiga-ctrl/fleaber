-- Mission 270 — stream_key column lock v2 (PUBLIC + explicit roles)

begin;

revoke all (stream_key, mux_stream_key) on table public.lives
  from public, anon, authenticated;

grant select (stream_key, mux_stream_key) on table public.lives
  to service_role;
grant insert (stream_key, mux_stream_key) on table public.lives
  to service_role;
grant update (stream_key, mux_stream_key) on table public.lives
  to service_role;

notify pgrst, 'reload schema';

commit;
