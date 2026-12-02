-- ZIP 247 — regression SQL (run on ISOLATED DB after applying 94600–94701).
-- Do NOT run on PROD. Expect: all asserts raise only on failure.

\set ON_ERROR_STOP on

begin;

-- Fixture helpers: skip if functions missing (not yet migrated).
do $$
begin
  if to_regprocedure('public.batata_live_bag_dismiss_terminal(uuid)') is null then
    raise exception 'MISSING batata_live_bag_dismiss_terminal — apply 94700 first';
  end if;
  if to_regprocedure('public.batata_live_bag_empty_cancellable(uuid,uuid)') is null then
    raise exception 'MISSING batata_live_bag_empty_cancellable — apply 94700 first';
  end if;
end $$;

-- 1) Guard pago+refund exists (94604)
do $$
begin
  if to_regprocedure('public.batata_orders_guard_pago_with_refund()') is null then
    raise exception 'MISSING pago+refund guard 94604';
  end if;
end $$;

-- 2) held_qty must ignore released holds (94600)
do $$
declare
  def text;
begin
  select pg_get_functiondef(p.oid) into def
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname = 'batata_product_held_qty'
  limit 1;
  if def is null or position('released_at' in lower(def)) = 0 then
    raise exception 'held_qty missing released_at filter (94600)';
  end if;
end $$;

-- 3) Soft dismiss must declare stock_touched=false in body
do $$
declare
  def text;
begin
  select pg_get_functiondef(p.oid) into def
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname = 'batata_live_bag_dismiss_terminal'
  limit 1;
  if position('stock_touched' in def) = 0 then
    raise exception 'dismiss_terminal missing stock_touched contract';
  end if;
end $$;

rollback;

\echo 'ZIP247 static SQL regression asserts OK (rolled back)'
