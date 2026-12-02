-- C1 ZIP 203 — C6 restante (P2): Moloni IDOR, envio falso, Hub playback/chat, lives secrets
-- IDs: C6-F-003, C6-F-008, C6-F-011, C6-F-012
-- ADDITIVE / PROD-safe. SQL only — aplicar em produção via pipeline habitual.

BEGIN;

-- ---------------------------------------------------------------------------
-- C6-F-003 — batata_moloni_enqueue_fleaber_product: só dono, admin ou service_role
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.batata_moloni_enqueue_fleaber_product(p_product_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_ref text;
  v_seller_id uuid;
  v_asin text;
  v_lpn text;
  v_job_id uuid;
  v_existing_link text;
  v_open uuid;
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
BEGIN
  SELECT p.ref_code, p.seller_id
    INTO v_ref, v_seller_id
  FROM public.products p
  WHERE p.id = p_product_id;

  IF NOT FOUND OR v_ref IS NULL OR v_ref NOT LIKE 'AMZ-%' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_amazon_import_product');
  END IF;

  IF v_role IS DISTINCT FROM 'service_role' THEN
    IF v_uid IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'error', 'unauthorized');
    END IF;
    IF NOT coalesce(public.batata_is_admin(), false)
       AND v_seller_id IS DISTINCT FROM v_uid THEN
      RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
    END IF;
  END IF;

  v_asin := upper(replace(v_ref, 'AMZ-', ''));

  SELECT l.moloni_product_id INTO v_existing_link
  FROM public.moloni_product_links l
  WHERE l.fleaber_product_id = p_product_id
    AND l.link_status = 'linked'
  LIMIT 1;
  IF v_existing_link IS NOT NULL THEN
    RETURN jsonb_build_object(
      'ok', true,
      'skipped', true,
      'reason', 'already_linked',
      'moloni_product_id', v_existing_link
    );
  END IF;

  SELECT j.id INTO v_open
  FROM public.moloni_sync_jobs j
  WHERE j.fleaber_product_id = p_product_id
    AND j.status IN ('pending', 'processing')
  LIMIT 1;
  IF v_open IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'skipped', true, 'reason', 'job_open', 'job_id', v_open);
  END IF;

  SELECT u.lpn INTO v_lpn
  FROM public.amazon_catalog_units u
  WHERE u.asin = v_asin
  ORDER BY u.created_at NULLS LAST
  LIMIT 1;

  INSERT INTO public.moloni_sync_jobs (
    fleaber_product_id, asin, lpn, fleaber_ref_code, status, zip, meta
  ) VALUES (
    p_product_id, v_asin, v_lpn, v_ref, 'pending', '176-C2',
    jsonb_build_object('source', 'enqueue_rpc')
  )
  RETURNING id INTO v_job_id;

  RETURN jsonb_build_object('ok', true, 'job_id', v_job_id, 'asin', v_asin);
EXCEPTION
  WHEN unique_violation THEN
    RETURN jsonb_build_object('ok', true, 'skipped', true, 'reason', 'job_open_race');
END;
$$;

-- ---------------------------------------------------------------------------
-- C6-F-008 — enviado por transportadora exige dpd_accept_at (anti estado falso)
-- Base: PROD def_batata_orders_guard_paid_status.sql (+ ramo enviado)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.batata_orders_guard_paid_status()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_old text;
  v_new text;
  v_is_buyer boolean;
  v_is_seller boolean;
  v_post_pay boolean;
  v_has_dispute boolean := false;
  v_released boolean := false;
  v_captured boolean := false;
  v_platform boolean := false;
  v_pm text;
  v_ship text;
  v_proof text;
  v_return_fsm boolean := false;
begin
  if v_uid is null or v_role is distinct from 'authenticated' then
    return NEW;
  end if;

  v_new := lower(trim(coalesce(NEW.status, '')));
  v_is_buyer := NEW.buyer_id is not null and NEW.buyer_id = v_uid;
  v_is_seller := (NEW.seller_id is not null and NEW.seller_id = v_uid);

  if TG_OP = 'INSERT' then
    if v_is_buyer and v_new in (
      'pago', 'concluido', 'devolvida', 'enviado', 'entregue', 'premio_rifa',
      'pedido_devolucao', 'em_devolucao', 'devolucao_entregue'
    ) then
      NEW.status := 'reserva_pendente';
    end if;
    return NEW;
  end if;

  v_old := lower(trim(coalesce(OLD.status, '')));
  if v_new is not distinct from v_old then
    return NEW;
  end if;

  v_pm := coalesce(OLD.payment_method, NEW.payment_method);
  v_ship := coalesce(OLD.shipping_method, NEW.shipping_method);
  v_platform := public.batata_is_platform_payment(v_pm);
  v_captured :=
    coalesce(OLD.amount_paid_cents, 0) > 0
    or coalesce(OLD.stripe_payment_intent_id, '') <> '';
  v_proof := coalesce(nullif(trim(coalesce(NEW.proof_url, OLD.proof_url)), ''), '');
  v_return_fsm := v_old in (
    'pedido_devolucao', 'em_devolucao', 'devolucao_entregue',
    'disputa_devolucao_vendedor'
  );

  if coalesce(nullif(trim(coalesce(OLD.stripe_refund_id, NEW.stripe_refund_id)), ''), '') <> ''
     or v_old in ('devolvida', 'cancelado', 'cancelled') then
    if v_new in (
      'pago', 'enviado', 'entregue', 'concluido',
      'pedido_devolucao', 'em_devolucao', 'devolucao_entregue',
      'disputa_devolucao_vendedor'
    ) then
      raise exception 'order_status_denied_after_refund' using errcode = '42501';
    end if;
  end if;

  if v_new in (
    'reserva_pendente', 'pendente', 'reservado',
    'aguarda_confirmacao', 'aguarda_pagamento'
  ) then
    if coalesce(OLD.shipped_at, NEW.shipped_at) is not null
       or v_old in ('enviado', 'entregue', 'concluido', 'concluído')
       or (v_captured and v_old = 'pago') then
      raise exception 'order_status_regression_denied' using errcode = '42501';
    end if;
  end if;

  v_released := OLD.wallet_release_processed_at is not null
    or NEW.wallet_release_processed_at is not null;

  v_post_pay := v_old in (
    'pago', 'enviado', 'entregue', 'concluido', 'premio_rifa',
    'pedido_devolucao', 'em_devolucao', 'devolucao_entregue',
    'disputa_devolucao_vendedor', 'devolvida'
  );

  if v_post_pay and v_new in ('cancelado', 'cancelled') then
    raise exception 'order_cancel_denied_post_pay' using errcode = '42501';
  end if;

  if v_platform and not v_captured then
    if v_new in (
      'pago', 'enviado', 'entregue', 'concluido',
      'pedido_devolucao', 'em_devolucao', 'devolucao_entregue',
      'disputa_devolucao_vendedor', 'devolvida'
    ) then
      raise exception 'order_status_requires_capture' using errcode = '42501';
    end if;
  end if;

  if v_is_buyer and not v_is_seller then
    if v_new = 'pago' and v_old is distinct from 'premio_rifa' then
      raise exception 'order_buyer_cannot_mark_pago' using errcode = '42501';
    end if;
    if v_new = 'enviado' then
      raise exception 'order_buyer_cannot_mark_enviado' using errcode = '42501';
    end if;
    if v_new = 'devolvida' then
      raise exception 'order_buyer_cannot_mark_devolvida' using errcode = '42501';
    end if;
    if v_new = 'devolucao_entregue' then
      raise exception 'order_buyer_cannot_mark_devolucao_entregue' using errcode = '42501';
    end if;

    if v_new = 'entregue' and v_old is distinct from 'enviado' then
      raise exception 'order_entregue_requires_enviado' using errcode = '42501';
    end if;

    if v_released and v_new in (
      'pedido_devolucao', 'em_devolucao', 'devolucao_entregue',
      'disputa_devolucao_vendedor'
    ) then
      raise exception 'order_return_after_release_denied' using errcode = '42501';
    end if;

    if v_new = 'pedido_devolucao' then
      if v_old not in ('concluido', 'entregue') then
        raise exception 'order_pedido_devolucao_denied' using errcode = '42501';
      end if;
      select exists(
        select 1 from public.order_disputes d
        where d.order_id = NEW.id
          and d.buyer_id = v_uid
          and lower(coalesce(d.status, '')) is distinct from 'recusada'
      ) into v_has_dispute;
      if not v_has_dispute then
        raise exception 'order_pedido_devolucao_requires_dispute' using errcode = '42501';
      end if;
    end if;

    if v_new = 'em_devolucao' and v_old is distinct from 'pedido_devolucao' then
      raise exception 'order_em_devolucao_requires_pedido' using errcode = '42501';
    end if;

    if v_new = 'concluido' then
      if v_return_fsm then
        raise exception 'order_concluido_denied_during_return' using errcode = '42501';
      end if;
      if v_old = 'pago' then
        if not public.batata_shipping_method_is_hand(v_ship) then
          raise exception 'order_concluido_requires_shipped'
            using errcode = '42501';
        end if;
      elsif v_old not in ('enviado', 'entregue') then
        raise exception 'order_concluido_denied' using errcode = '42501';
      end if;
    end if;
  end if;

  if v_is_seller then
    if v_return_fsm and v_new in ('enviado', 'entregue', 'pago', 'concluido') then
      raise exception 'order_return_in_progress' using errcode = '42501';
    end if;

    if v_new = 'pedido_devolucao' then
      raise exception 'order_seller_cannot_mark_pedido_devolucao'
        using errcode = '42501';
    end if;

    if v_new = 'pago' and v_old is distinct from 'pago' then
      if public.batata_is_off_platform_payment(v_pm) then
        if v_proof = '' then
          raise exception 'order_mbway_pago_requires_proof' using errcode = '42501';
        end if;
      elsif not v_captured then
        raise exception 'order_seller_pago_requires_capture' using errcode = '42501';
      end if;
    end if;

    if v_old = 'concluido' and v_new is distinct from 'concluido' then
      raise exception 'order_concluido_immutable_for_seller' using errcode = '42501';
    end if;

    if v_new = 'concluido' then
      raise exception 'order_seller_cannot_mark_concluido' using errcode = '42501';
    end if;

    if v_new = 'entregue' then
      raise exception 'order_seller_cannot_mark_entregue' using errcode = '42501';
    end if;

    if v_new = 'enviado' then
      if v_old is distinct from 'pago' and not v_captured then
        raise exception 'order_ship_requires_pago' using errcode = '42501';
      end if;
      if not public.batata_shipping_method_is_hand(v_ship)
         and coalesce(OLD.dpd_accept_at, NEW.dpd_accept_at) is null then
        raise exception 'order_ship_requires_carrier_accept' using errcode = '42501';
      end if;
    end if;

    if v_new = 'em_devolucao' and v_old is distinct from 'pedido_devolucao' then
      raise exception 'order_em_devolucao_requires_pedido' using errcode = '42501';
    end if;

    if v_new = 'devolucao_entregue' and v_old is distinct from 'em_devolucao' then
      raise exception 'order_devolucao_entregue_denied' using errcode = '42501';
    end if;

    if v_new = 'devolvida' then
      if v_old is distinct from 'devolucao_entregue' then
        raise exception 'order_devolvida_denied' using errcode = '42501';
      end if;
      select exists(
        select 1 from public.order_disputes d
        where d.order_id = NEW.id
          and exists (
            select 1 from public.orders o
            where o.id = d.order_id and o.seller_id = v_uid
          )
          and lower(coalesce(d.status, '')) is distinct from 'recusada'
      ) into v_has_dispute;
      if not v_has_dispute then
        raise exception 'order_devolvida_requires_dispute' using errcode = '42501';
      end if;
    end if;
  end if;

  if not v_is_buyer and not v_is_seller then
    raise exception 'order_status_not_party' using errcode = '42501';
  end if;

  return NEW;
end;
$function$;

comment on function public.batata_orders_guard_paid_status() is
  'C6-F-008: enviado não-mão exige dpd_accept_at. Demais ramos = PROD 20260902190000.';

-- ---------------------------------------------------------------------------
-- C6-F-011 — playback Hub: anular mux_playback_id fora de live+active; VOD só ended
-- (reverte leak de 20261110160000; mantém cancelled no WHERE)
-- ---------------------------------------------------------------------------
create or replace view public.hub_lives_public
with (security_barrier = true)
as
select
  l.id,
  coalesce(l.seller_id, l.vendedor_id) as seller_id,
  hp.handle as seller_handle,
  l.title,
  l.status,
  coalesce(l.is_active, false) as is_active,
  case
    when lower(trim(coalesce(l.status, ''))) = 'live'
         and coalesce(l.is_active, false) = true
      then l.mux_playback_id
    else null
  end as mux_playback_id,
  case
    when lower(trim(coalesce(l.status, ''))) = 'ended'
      then l.mux_vod_playback_id
    else null
  end as mux_vod_playback_id,
  coalesce(l.viewer_count, 0) as viewer_count,
  l.went_live_at,
  l.created_at,
  l.publish_backend,
  l.cover_id
from public.lives l
join public.hub_profiles_public hp
  on hp.id = coalesce(l.seller_id, l.vendedor_id)
where lower(trim(coalesce(l.status, ''))) in (
  'scheduled', 'live', 'ended', 'cancelled'
);

grant select on public.hub_lives_public to anon, authenticated;

create or replace view public.hub_lives_discovery_public
with (security_barrier = true)
as
select
  l.id,
  coalesce(l.seller_id, l.vendedor_id) as seller_id,
  public.batata_profile_discovery_slug(p.handle, p.handle_suggested, p.full_name)
    as seller_handle,
  nullif(trim(p.full_name), '') as seller_name,
  nullif(trim(p.photo_url), '') as seller_photo_url,
  l.title,
  l.status,
  coalesce(l.is_active, false) as is_active,
  case
    when lower(trim(coalesce(l.status, ''))) = 'live'
         and coalesce(l.is_active, false) = true
      then l.mux_playback_id
    else null
  end as mux_playback_id,
  case
    when lower(trim(coalesce(l.status, ''))) = 'ended'
      then l.mux_vod_playback_id
    else null
  end as mux_vod_playback_id,
  coalesce(l.viewer_count, 0) as viewer_count,
  l.went_live_at,
  l.created_at,
  l.publish_backend,
  l.cover_id
from public.lives l
inner join public.profiles p
  on p.id = coalesce(l.seller_id, l.vendedor_id)
where coalesce(p.hub_published, false) = true
  and coalesce(p.vacation_mode, false) = false
  and length(
    public.batata_profile_discovery_slug(p.handle, p.handle_suggested, p.full_name)
  ) >= 2
  and (
    (
      lower(trim(coalesce(l.status, ''))) = 'live'
      and coalesce(l.is_active, false) = true
    )
    or (
      lower(trim(coalesce(l.status, ''))) = 'live'
      and coalesce(l.is_active, false) = false
    )
    or (
      lower(trim(coalesce(l.status, ''))) = 'scheduled'
    )
    or (
      lower(trim(coalesce(l.status, ''))) = 'ended'
    )
    or (
      lower(trim(coalesce(l.status, ''))) = 'cancelled'
    )
  );

grant select on public.hub_lives_discovery_public to anon, authenticated;

-- ---------------------------------------------------------------------------
-- C6-F-012 — chat público Hub: sem espelho Facebook (só fleaber/hub)
-- ---------------------------------------------------------------------------
create or replace view public.hub_live_messages_public
with (security_barrier = true)
as
select
  m.id,
  m.live_id,
  m.kind,
  m.body,
  m.sender_label,
  m.tip_amount,
  m.created_at,
  coalesce(m.channel, 'fleaber') as channel
from public.live_messages m
join public.hub_lives_public hl on hl.id = m.live_id
where m.kind in ('chat', 'tip', 'system')
  and lower(trim(coalesce(m.channel, 'fleaber'))) in ('fleaber', 'hub');

comment on view public.hub_live_messages_public is
  'C6-F-012: chat público directo — sem channel facebook (vendedor vê na policy base).';

grant select on public.hub_live_messages_public to anon, authenticated;

-- ---------------------------------------------------------------------------
-- stream_key retest — GRANT SELECT em lives não deve incluir stream_key (20261110170000)
-- Reaplicar REVOKE defensivo se migração anterior não tiver corrido ou grants regressarem.
-- ---------------------------------------------------------------------------
revoke select (
  stream_key,
  mux_stream_key,
  mux_live_id,
  livekit_egress_id
) on table public.lives from authenticated, anon;

notify pgrst, 'reload schema';

COMMIT;
