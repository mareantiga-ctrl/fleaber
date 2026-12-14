-- Mission 321 / OWN-E86-SEARCH-CARD-OPENS-GRAVADO / LM-01183+LM-01255
-- Expose product_id (+ checkout_product_id) on Hub live-item views so
-- search cards can open the marketplace PDP instead of the GRAVADO player.

create or replace view public.hub_live_items_public
with (security_barrier = true, security_invoker = false)
as
select
  li.id,
  li.live_id,
  hl.seller_id,
  hl.seller_handle,
  li.ref_code,
  li.title,
  li.photo_url,
  li.price,
  coalesce(li.is_active, false) as is_active,
  li.status,
  li.item_kind,
  li.clothing_size,
  li.gender,
  li.created_at,
  li.product_id,
  li.checkout_product_id
from public.live_items li
join public.hub_lives_public hl on hl.id = li.live_id
where lower(trim(coalesce(hl.status, ''))) = any (array['live'::text, 'ended'::text])
  and (
    lower(trim(coalesce(hl.status, ''))) = 'ended'
    or coalesce(hl.is_active, false) = true
  )
  and lower(trim(coalesce(li.status, ''))) <> all (
    array['paused'::text, 'inactive'::text, 'sold'::text, 'reserved_full'::text]
  )
  and (
    lower(trim(coalesce(li.item_kind, ''))) = 'marketplace_product'
    or coalesce(li.quantity, 0) > 0
  )
  and (
    lower(trim(coalesce(hl.status, ''))) = 'ended'
    or coalesce((public.batata_live_item_stock(li.id) ->> 'available_qty')::integer, 0) > 0
  );

create or replace view public.hub_live_items_discovery_public
with (security_barrier = true, security_invoker = false)
as
select
  li.id,
  li.live_id,
  hl.seller_id,
  hl.seller_handle,
  li.ref_code,
  li.title,
  li.photo_url,
  li.price,
  coalesce(li.is_active, false) as is_active,
  li.status,
  li.item_kind,
  li.clothing_size,
  li.gender,
  li.created_at,
  li.product_id,
  li.checkout_product_id
from public.live_items li
join public.hub_lives_discovery_public hl on hl.id = li.live_id
where lower(trim(coalesce(hl.status, ''))) = any (array['live'::text, 'ended'::text])
  and (
    lower(trim(coalesce(hl.status, ''))) = 'ended'
    or coalesce(hl.is_active, false) = true
  )
  and lower(trim(coalesce(li.status, ''))) <> all (
    array['paused'::text, 'inactive'::text, 'sold'::text, 'reserved_full'::text]
  )
  and (
    lower(trim(coalesce(li.item_kind, ''))) = 'marketplace_product'
    or coalesce(li.quantity, 0) > 0
  )
  and (
    lower(trim(coalesce(hl.status, ''))) = 'ended'
    or coalesce((public.batata_live_item_stock(li.id) ->> 'available_qty')::integer, 0) > 0
  );

grant select on public.hub_live_items_public to anon, authenticated, service_role;
grant select on public.hub_live_items_discovery_public to anon, authenticated, service_role;

notify pgrst, 'reload schema';
