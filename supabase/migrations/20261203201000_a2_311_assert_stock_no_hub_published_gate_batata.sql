-- A2 Mission 311 — commerce parity guard (align with A1 AD-311-01/02).
-- Contract: public commercial offer (App ↔ Hub catalog / lives / recorded / stock
-- visibility) MUST NOT be gated by profiles.hub_published.
-- Showcase/vitrine (hub_profiles_public) may still use hub_published — A1 owns that.
--
-- This migration does NOT rewrite batata_live_item_stock (A1 20261203193000 already
-- removed the visitor hub_published gate on PROD). It only fails closed if the gate
-- is reintroduced by a later patch.

do $$
declare
  v_def text;
begin
  select pg_get_functiondef(p.oid)
    into v_def
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and p.proname = 'batata_live_item_stock'
  limit 1;

  if v_def is null then
    raise exception 'a2_311_contract: batata_live_item_stock missing';
  end if;

  -- Historical gate patterns (310.2 and earlier). Comment-only mentions of
  -- hub_published (e.g. "no longer gates") are OK.
  if position('into v_hub' in v_def) > 0
     and position('hub_published' in v_def) > 0
     and position('coalesce(p.hub_published' in v_def) > 0 then
    raise exception
      'a2_311_contract: batata_live_item_stock still gates visitors on hub_published — apply/restore A1-311 unified catalog stock body';
  end if;

  raise notice 'a2_311_contract: batata_live_item_stock OK (no hub_published visitor gate)';
end $$;
