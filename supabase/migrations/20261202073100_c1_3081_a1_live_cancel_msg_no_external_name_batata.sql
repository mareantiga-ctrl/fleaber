-- DRAFT (A1b / mission 308.1) — NOT APPLIED to PROD.
-- TARGET (C1): supabase/migrations/20261202073100_c1_3081_a1_live_cancel_msg_no_external_name_batata.sql
-- Closes residual write-path PII: batata_ingest_ocr_reservation_v2 (2 overloads) writes
--   '↩ ' || <external_display_name (Facebook full name)> || ' cancelou a reserva de ...'
-- into live_messages (channel 'fleaber'). Hub view masks it, but the RAW table is readable by any authenticated
-- viewer of an active/ended live (policy live_messages_select_scoped) -> raw leak (proved in
-- provas/A1_3081_PII_LATENT_EMITTERS.json). Matches the 20261202070000 policy: «Um comprador».
-- Minimal: textual replace of the single expression in each overload; CREATE OR REPLACE keeps GRANTs.
-- Rollback-proof (2 overloads x 1 replacement, compiles, persisted unchanged): provas/A1_3081_PII_CANCEL_PATCH_ROLLBACK.json
do $$
declare
  r record;
  v_src text := $s$'↩ ' || coalesce(nullif(trim(v_row.external_display_name), ''), 'Comprador')$s$;
  v_new text := $s$'↩ ' || 'Um comprador'$s$;
  v_def text;
  v_n int := 0;
begin
  for r in
    select p.oid from pg_proc p
    where p.proname = 'batata_ingest_ocr_reservation_v2' and p.pronamespace = 'public'::regnamespace
  loop
    v_def := pg_get_functiondef(r.oid);
    if position(v_src in v_def) > 0 then
      execute replace(v_def, v_src, v_new);
      v_n := v_n + 1;
    end if;
  end loop;
  if v_n <> 2 then
    raise exception 'expected 2 overloads patched, got %', v_n;
  end if;
end $$;

-- Historical backfill (idempotent, no deletion of history; only the display text): any past row with a name
-- before «cancelou a reserva» -> «Um comprador». (Prod today: 0 rows match — checked; safe no-op.)
update public.live_messages
set body = regexp_replace(body, '^↩ .+? cancelou a reserva', '↩ Um comprador cancelou a reserva')
where kind = 'system' and body ~ '^↩ .+? cancelou a reserva'
  and body !~ '^↩ (Um comprador|Reserva cancelada pelo comprador)';
