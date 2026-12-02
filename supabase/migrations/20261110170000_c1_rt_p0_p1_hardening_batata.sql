-- C1 ZIP 194 — Red Team P0/P1 hardening (PROD)
-- IDs: C4-F-R12-021, C4-F-R9-004, C4-F-R11-008, C3-F-R7B-0116, C4-F-R12-013
-- + C5-F-003 (férias na discovery Hub)
-- ADDITIVE / fail-closed. Sem alterar arquitectura comercial.
-- NÃO imprime secrets.

BEGIN;

-- ---------------------------------------------------------------------------
-- P0 C4-F-R12-021 — lives: sem SELECT de stream keys para anon/authenticated
-- ---------------------------------------------------------------------------
revoke select on table public.lives from authenticated;
revoke select on table public.lives from anon;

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
) on table public.lives to authenticated, anon;

-- Secrets NÃO concedidos: stream_key, mux_stream_key, mux_live_id, livekit_egress_id
grant select on table public.lives to service_role;

-- ---------------------------------------------------------------------------
-- P1 C4-F-R9-004 — expire holds: só service_role; ignorar p_now do cliente
-- ---------------------------------------------------------------------------
create or replace function public.batata_expire_reservation_holds(
  p_now timestamptz default now()
)
returns integer
language plpgsql
security definer
set search_path = public
as $fn$
declare
  r record;
  v_count integer := 0;
  v_cut timestamptz := now(); -- nunca confiar no relógio do cliente
begin
  -- p_now mantido na assinatura por compat cron; deliberadamente ignorado.
  perform set_config('batata.expire_holds_ignored_p_now', coalesce(p_now::text, ''), true);

  for r in
    select o.id
    from public.orders o
    where lower(trim(coalesce(o.status, ''))) in ('reserva_pendente', 'reservado')
      and o.reservation_expires_at is not null
      and o.reservation_expires_at < v_cut
    for update skip locked
  loop
    perform set_config('batata.allow_internal_order_cols', '1', true);
    update public.orders
    set status = 'cancelado'
    where id = r.id
      and lower(trim(coalesce(status, ''))) in ('reserva_pendente', 'reservado');
    if found then
      v_count := v_count + 1;
    end if;
  end loop;
  return v_count;
end;
$fn$;

comment on function public.batata_expire_reservation_holds(timestamptz) is
  'Cancela holds expirados. Usa now() servidor; p_now ignorado (anti mass-expire JWT). Só service_role.';

revoke all on function public.batata_expire_reservation_holds(timestamptz)
  from public, anon, authenticated;
grant execute on function public.batata_expire_reservation_holds(timestamptz)
  to service_role;

-- ---------------------------------------------------------------------------
-- P1 C4-F-R11-008 — JWT não reabre encomendas canceladas
-- ---------------------------------------------------------------------------
create or replace function public.batata_orders_guard_no_reopen_cancelled()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_uid uuid := auth.uid();
  v_role text := coalesce(auth.role(), '');
  v_old text;
  v_new text;
begin
  if v_uid is null or v_role is distinct from 'authenticated' then
    return NEW;
  end if;
  if TG_OP is distinct from 'UPDATE' then
    return NEW;
  end if;
  v_old := lower(trim(coalesce(OLD.status, '')));
  v_new := lower(trim(coalesce(NEW.status, '')));
  if v_old in ('cancelado', 'cancelled') and v_new is distinct from v_old then
    NEW.status := OLD.status;
  end if;
  return NEW;
end;
$fn$;

drop trigger if exists trg_batata_orders_guard_no_reopen_cancelled on public.orders;
create trigger trg_batata_orders_guard_no_reopen_cancelled
  before update on public.orders
  for each row
  execute function public.batata_orders_guard_no_reopen_cancelled();

comment on function public.batata_orders_guard_no_reopen_cancelled() is
  'C4-F-R11-008: JWT authenticated não reabre cancelado→outro estado. service_role OK.';

-- ---------------------------------------------------------------------------
-- P1 C3-F-R7B-0116 — preço >= 0
-- ---------------------------------------------------------------------------
update public.products
set price = 0
where price is not null and price < 0;

do $price_chk$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'products_price_nonnegative_chk'
      and conrelid = 'public.products'::regclass
  ) then
    alter table public.products
      add constraint products_price_nonnegative_chk
      check (price is null or price >= 0);
  end if;
end;
$price_chk$;

-- ---------------------------------------------------------------------------
-- P1 C4-F-R12-013 — storage chat_media product_photos (policies em falta em PROD)
-- ---------------------------------------------------------------------------
drop policy if exists chat_media_auth_insert on storage.objects;
create policy chat_media_auth_insert
  on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id = 'chat_media'
    and auth.uid() is not null
    and name not like 'order_proofs/%'
    and name not like 'order_disputes/%'
    and name not like 'chat_uploads/%'
    and (
      name like ('product_photos/' || auth.uid()::text || '/%')
      or name like ('profile_photos/' || auth.uid()::text || '/%')
      or name like ('live_item_photos/' || auth.uid()::text || '/%')
      or name like ('live_raffle_prize/' || auth.uid()::text || '/%')
    )
  );

drop policy if exists chat_media_auth_update_own on storage.objects;
create policy chat_media_auth_update_own
  on storage.objects
  for update
  to authenticated
  using (
    bucket_id = 'chat_media'
    and auth.uid() is not null
    and (
      name like ('product_photos/' || auth.uid()::text || '/%')
      or name like ('profile_photos/' || auth.uid()::text || '/%')
      or name like ('live_item_photos/' || auth.uid()::text || '/%')
      or name like ('live_raffle_prize/' || auth.uid()::text || '/%')
    )
  )
  with check (
    bucket_id = 'chat_media'
    and auth.uid() is not null
    and (
      name like ('product_photos/' || auth.uid()::text || '/%')
      or name like ('profile_photos/' || auth.uid()::text || '/%')
      or name like ('live_item_photos/' || auth.uid()::text || '/%')
      or name like ('live_raffle_prize/' || auth.uid()::text || '/%')
    )
  );

drop policy if exists chat_media_auth_delete_own on storage.objects;
create policy chat_media_auth_delete_own
  on storage.objects
  for delete
  to authenticated
  using (
    bucket_id = 'chat_media'
    and auth.uid() is not null
    and (
      name like ('product_photos/' || auth.uid()::text || '/%')
      or name like ('profile_photos/' || auth.uid()::text || '/%')
      or name like ('live_item_photos/' || auth.uid()::text || '/%')
      or name like ('live_raffle_prize/' || auth.uid()::text || '/%')
    )
  );

-- Catálogo público: SELECT só product_photos (e afins), não chat_uploads.
drop policy if exists chat_media_public_catalog_select on storage.objects;
drop policy if exists chat_media_owner_catalog_select on storage.objects;
create policy chat_media_public_catalog_select
  on storage.objects
  for select
  to anon, authenticated
  using (
    bucket_id = 'chat_media'
    and (
      name like 'product_photos/%'
      or name like 'profile_photos/%'
      or name like 'live_item_photos/%'
      or name like 'live_raffle_prize/%'
    )
  );

create policy chat_media_owner_catalog_select
  on storage.objects
  for select
  to authenticated
  using (
    bucket_id = 'chat_media'
    and auth.uid() is not null
    and (
      name like ('product_photos/' || auth.uid()::text || '/%')
      or name like ('profile_photos/' || auth.uid()::text || '/%')
      or name like ('live_item_photos/' || auth.uid()::text || '/%')
      or name like ('live_raffle_prize/' || auth.uid()::text || '/%')
    )
  );

-- ---------------------------------------------------------------------------
-- C5-F-003 — discovery Hub: ocultar vendedores em férias (como Home)
-- ---------------------------------------------------------------------------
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
  l.mux_playback_id,
  l.mux_vod_playback_id,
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

notify pgrst, 'reload schema';

commit;
