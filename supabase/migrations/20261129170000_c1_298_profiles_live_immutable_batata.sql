-- C1-298 follow-up / F-A1-297-001 — is_live e total_lives só via serviço interno.
-- JWT seller PATCH directo continua a falhar (não enfraquece RLS).

begin;

CREATE OR REPLACE FUNCTION public.batata_profiles_guard_live_counters()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_role text := coalesce(auth.role(), '');
  v_internal boolean := coalesce(current_setting('batata.wallet_internal', true), '') = '1'
    or coalesce(current_setting('batata.allow_internal_order_cols', true), '') = '1'
    or coalesce(current_setting('batata.live_internal', true), '') = '1';
BEGIN
  IF TG_OP <> 'UPDATE' THEN
    RETURN NEW;
  END IF;

  IF NEW.is_live IS NOT DISTINCT FROM OLD.is_live
     AND NEW.total_lives IS NOT DISTINCT FROM OLD.total_lives THEN
    RETURN NEW;
  END IF;

  -- service_role / engine / admin — permitido
  IF v_role = 'service_role'
     OR v_internal
     OR coalesce(public.batata_is_admin(), false) THEN
    RETURN NEW;
  END IF;

  RAISE EXCEPTION 'profile_live_fields_immutable'
    USING ERRCODE = '42501';
END;
$function$;

DROP TRIGGER IF EXISTS trg_batata_profiles_guard_live_counters ON public.profiles;
CREATE TRIGGER trg_batata_profiles_guard_live_counters
  BEFORE UPDATE OF is_live, total_lives ON public.profiles
  FOR EACH ROW
  EXECUTE FUNCTION public.batata_profiles_guard_live_counters();

REVOKE ALL ON FUNCTION public.batata_profiles_guard_live_counters() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.batata_profiles_guard_live_counters()
  TO authenticated, service_role;

-- Engine que conta lives: marcar GUC antes do UPDATE (evita falso positivo).
CREATE OR REPLACE FUNCTION public.batata_profiles_refresh_total_lives()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_seller uuid;
begin
  perform set_config('batata.live_internal', '1', true);

  if tg_op = 'DELETE' then
    v_seller := coalesce(old.seller_id, old.vendedor_id);
  else
    v_seller := coalesce(new.seller_id, new.vendedor_id);
  end if;

  if v_seller is null then
    return coalesce(new, old);
  end if;

  update public.profiles
  set total_lives = (
    select count(*)::int
    from public.lives l
    where coalesce(l.seller_id, l.vendedor_id) = v_seller
      and lower(coalesce(l.status, '')) in ('ended', 'live', 'scheduled')
  )
  where id = v_seller;

  if tg_op = 'UPDATE' then
    if coalesce(old.seller_id, old.vendedor_id) is distinct from v_seller
       and coalesce(old.seller_id, old.vendedor_id) is not null then
      update public.profiles
      set total_lives = (
        select count(*)::int
        from public.lives l
        where coalesce(l.seller_id, l.vendedor_id) = coalesce(old.seller_id, old.vendedor_id)
          and lower(coalesce(l.status, '')) in ('ended', 'live', 'scheduled')
      )
      where id = coalesce(old.seller_id, old.vendedor_id);
    end if;
  end if;

  return coalesce(new, old);
end;
$function$;

commit;
