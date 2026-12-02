-- Mission 278.2 — Android authenticated Home failed with:
-- PostgrestException permission denied for table lives (42501)
-- Fix: grant SELECT to authenticated. RLS policies remain the access control.
-- BATATA: do not disable RLS; do not broaden policies here.

grant select on table public.lives to authenticated;
grant select on table public.lives to anon;
