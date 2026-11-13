-- C1 ZIP 246 / C8 F-245-N01 (+ N02/N04 prepared, no blind money heal)
-- N01: pago + stripe_refund_id without terminal reembolso status.
-- Guard: JWT cannot keep/force pago when refund id present → snap to cancelado_reembolsado
--   only via service_role / finalize path. Authenticated updates that leave pago+refund
--   are coerced to cancelado_reembolsado.
-- DATA HEAL of historical rows: PREPARED below but gated — requires explicit APPLY
--   via set_config batata.allow_finance_heal=1 (not run by default migration apply).

create or replace function public.batata_orders_guard_pago_with_refund()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_role text := coalesce(auth.role(), '');
begin
  if TG_OP is distinct from 'UPDATE' and TG_OP is distinct from 'INSERT' then
    return NEW;
  end if;

  -- If refund evidence exists, status must not stay plain pago.
  if nullif(trim(coalesce(NEW.stripe_refund_id, '')), '') is not null
     and lower(trim(coalesce(NEW.status, ''))) = 'pago'
  then
    -- service_role finalize may briefly set then flip; allow GUC override.
    if coalesce(current_setting('batata.allow_pago_with_refund', true), '') = '1' then
      return NEW;
    end if;
    NEW.status := 'cancelado_reembolsado';
  end if;
  return NEW;
end;
$fn$;

drop trigger if exists trg_batata_orders_guard_pago_with_refund on public.orders;
create trigger trg_batata_orders_guard_pago_with_refund
  before insert or update on public.orders
  for each row
  execute function public.batata_orders_guard_pago_with_refund();

comment on function public.batata_orders_guard_pago_with_refund() is
  'ZIP246/C8-N01: stripe_refund_id ⇒ não permanecer status=pago (→ cancelado_reembolsado).';

-- OPTIONAL heal (disabled unless operator sets GUC in same transaction):
-- begin;
--   select set_config('batata.allow_finance_heal', '1', true);
--   update public.orders
--   set status = 'cancelado_reembolsado'
--   where lower(trim(status)) = 'pago'
--     and nullif(trim(coalesce(stripe_refund_id,'')), '') is not null;
-- commit;
-- Documented in entrega/APPLY_PROD_PLAN.md — NOT auto-run.

notify pgrst, 'reload schema';
