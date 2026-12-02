-- Mission 280 / F-A1-001 + F-A1-002
-- Root cause: 20261121163000 granted SELECT ON TABLE lives to anon/authenticated,
-- re-opening mux_stream_key / stream_key after Mission 270 column whitelist.
-- Fix: restore whitelist aligned with LivesTable.selectColumns; secrets = service_role only.
-- BATATA: keep ended/live feed RLS; do not hide public playback columns.

begin;

revoke select on table public.lives from anon, authenticated;

grant select (
  id,
  created_at,
  vendedor_id,
  playback_id,
  is_active,
  title,
  status,
  seller_id,
  mux_playback_id,
  publish_backend,
  livekit_room_name,
  mux_asset_id,
  mux_vod_playback_id,
  viewer_count,
  went_live_at,
  ended_at,
  cover_id
) on table public.lives to anon, authenticated;

-- Explicit deny on ingest / control-plane secrets
revoke select (stream_key, mux_stream_key, mux_live_id, livekit_egress_id)
  on table public.lives from anon, authenticated;
revoke insert (stream_key, mux_stream_key, mux_live_id, livekit_egress_id)
  on table public.lives from anon, authenticated;
revoke update (stream_key, mux_stream_key, mux_live_id, livekit_egress_id)
  on table public.lives from anon, authenticated;

grant select (stream_key, mux_stream_key, mux_live_id, livekit_egress_id)
  on table public.lives to service_role;
grant insert (stream_key, mux_stream_key, mux_live_id, livekit_egress_id)
  on table public.lives to service_role;
grant update (stream_key, mux_stream_key, mux_live_id, livekit_egress_id)
  on table public.lives to service_role;

-- Defense in depth: clear ingest keys on ended/inactive rows (QA + historical).
-- Active/live rows keep keys for Edge publisher until complete-mux-live.
update public.lives
set
  stream_key = null,
  mux_stream_key = null
where coalesce(status, '') = 'ended'
   or coalesce(is_active, false) = false;

notify pgrst, 'reload schema';

commit;
