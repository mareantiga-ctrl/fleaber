-- C1 ZIP 247 / C8-N04 — prevent NEW pago rows with null amount_paid_cents.
-- Does NOT heal legacy rows (STOP data). Historical nulls remain until GO heal.

create or replace function public.batata_orders_guard_pago_amount_paid()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
begin
  if TG_OP is distinct from 'UPDATE' and TG_OP is distinct from 'INSERT' then
    return NEW;
  end if;

  if lower(trim(coalesce(NEW.status, ''))) = 'pago'
     and NEW.amount_paid_cents is null
  then
    -- Allow explicit ops override in same txn (heal/classification).
    if coalesce(current_setting('batata.allow_pago_null_amount', true), '') = '1' then
      return NEW;
    end if;
    raise exception 'pago_requires_amount_paid_cents'
      using errcode = 'check_violation',
            hint = 'Set amount_paid_cents before status=pago, or batata.allow_pago_null_amount=1 for classified heal';
  end if;
  return NEW;
end;
$fn$;

drop trigger if exists trg_batata_orders_guard_pago_amount_paid on public.orders;
create trigger trg_batata_orders_guard_pago_amount_paid
  before insert or update on public.orders
  for each row
  execute function public.batata_orders_guard_pago_amount_paid();

comment on function public.batata_orders_guard_pago_amount_paid() is
  'ZIP247/C8-N04: status=pago requires amount_paid_cents (unless GUC allow heal).';

notify pgrst, 'reload schema';
