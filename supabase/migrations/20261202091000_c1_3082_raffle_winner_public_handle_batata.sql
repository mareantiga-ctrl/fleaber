-- C1-308.2 — rifa: anúncio público usa handle (nome público), não full_name (PII).
-- Arquitectura Hub: hub_profiles_public já não expõe full_name; handle é superfície pública.
-- Master Control 308.2: preservar privacidade nas superfícies públicas.
-- Substituição mínima no corpo de batata_draw_live_raffle_winners (todas as overloads).

DO $$
DECLARE
  r record;
  v_def text;
  v_src text := $s$select coalesce(nullif(trim(p.full_name), ''), 'Participante')
    into v_winner_name
  from public.profiles p
  where p.id = v_winner_uid;$s$;
  v_new text := $s$select coalesce(
      nullif(trim(p.handle), ''),
      nullif(trim(p.handle_suggested), ''),
      'Participante'
    )
    into v_winner_name
  from public.profiles p
  where p.id = v_winner_uid;$s$;
  v_n int := 0;
BEGIN
  FOR r IN
    SELECT p.oid
    FROM pg_proc p
    WHERE p.proname = 'batata_draw_live_raffle_winners'
      AND p.pronamespace = 'public'::regnamespace
  LOOP
    v_def := pg_get_functiondef(r.oid);
    IF position(v_src IN v_def) > 0 THEN
      EXECUTE replace(v_def, v_src, v_new);
      v_n := v_n + 1;
    ELSIF position('p.full_name' IN v_def) > 0
       AND position('ganhou a Rifa' IN v_def) > 0 THEN
      -- Fallback: qualquer full_name no bloco do vencedor
      v_def := replace(
        v_def,
        'nullif(trim(p.full_name), '''')',
        'nullif(trim(coalesce(p.handle, p.handle_suggested)), '''')'
      );
      EXECUTE v_def;
      v_n := v_n + 1;
    END IF;
  END LOOP;
  IF v_n < 1 THEN
    RAISE NOTICE 'batata_draw_live_raffle_winners: no full_name winner patch applied (already public?)';
  END IF;
END $$;

NOTIFY pgrst, 'reload schema';
