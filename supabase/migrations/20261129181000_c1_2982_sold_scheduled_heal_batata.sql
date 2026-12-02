-- C1-298.2 — F-A4-297-009 (sold keep list_on_marketplace) + F-A4-297-011 (scheduled sem ended_at).
-- products schema: quantity + list_on_marketplace (sem coluna status).

do $$
begin
  perform set_config('batata.allow_internal_product_ops', '1', true);
exception when others then
  null;
end $$;

create or replace function public.batata_products_unlist_when_unavailable()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if coalesce(new.quantity, 0) <= 0 then
    new.list_on_marketplace := false;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_batata_products_unlist_when_unavailable on public.products;
create trigger trg_batata_products_unlist_when_unavailable
  before insert or update of quantity, list_on_marketplace
  on public.products
  for each row execute function public.batata_products_unlist_when_unavailable();

-- Backfill: quantity<=0 ainda listados.
update public.products p
set list_on_marketplace = false
where coalesce(p.list_on_marketplace, false) = true
  and coalesce(p.quantity, 1) <= 0;

-- Também: produtos com encomenda paga/concluída que esgotou stock residual.
-- (quantity já deve estar 0; reforço best-effort)

-- Lives scheduled órfãs (>48h, nunca went_live) → ended (F-A4-297-011).
update public.lives
set
  status = 'ended',
  is_active = false,
  ended_at = coalesce(ended_at, timezone('utc', now()))
where status = 'scheduled'
  and coalesce(is_active, false) = false
  and went_live_at is null
  and ended_at is null
  and created_at < timezone('utc', now()) - interval '48 hours';

notify pgrst, 'reload schema';
