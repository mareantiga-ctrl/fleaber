-- Mission 270 / P1 stream_key exposure
-- Table-level SELECT re-grants all columns; column REVOKE alone is unreliable here.
-- Pattern: REVOKE table SELECT from clients, GRANT SELECT only on non-secret columns.

begin;

revoke select on table public.lives from anon, authenticated;

-- Safe public/app columns (intersect with existing — omit missing quietly via DO)
do $$
declare
  cols text;
begin
  select string_agg(quote_ident(c.column_name), ', ' order by c.ordinal_position)
  into cols
  from information_schema.columns c
  where c.table_schema = 'public'
    and c.table_name = 'lives'
    and c.column_name in (
      'id', 'seller_id', 'vendedor_id', 'title', 'status', 'is_active',
      'created_at', 'ended_at', 'started_at', 'mux_playback_id',
      'mux_vod_playback_id', 'viewer_count', 'cover_url', 'thumbnail_url'
    );
  if cols is null or length(cols) < 2 then
    raise exception 'lives safe column whitelist empty';
  end if;
  execute format(
    'grant select (%s) on table public.lives to anon, authenticated',
    cols
  );
end $$;

-- Belt: explicit deny on secrets if somehow re-granted
revoke select (stream_key, mux_stream_key) on table public.lives
  from anon, authenticated;
revoke insert (stream_key, mux_stream_key) on table public.lives
  from anon, authenticated;
revoke update (stream_key, mux_stream_key) on table public.lives
  from anon, authenticated;

grant select (stream_key, mux_stream_key) on table public.lives to service_role;
grant insert (stream_key, mux_stream_key) on table public.lives to service_role;
grant update (stream_key, mux_stream_key) on table public.lives to service_role;

notify pgrst, 'reload schema';

commit;
