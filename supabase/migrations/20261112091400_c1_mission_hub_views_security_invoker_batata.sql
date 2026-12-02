-- C1 mission · M-A-006: Hub views as security_invoker when supported.
do $$
declare
  r record;
begin
  for r in
    select c.relname as view_name
    from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relkind = 'v'
      and (
        c.relname like 'hub_%'
        or c.relname in ('notifications_view')
      )
  loop
    begin
      execute format(
        'alter view public.%I set (security_invoker = true)',
        r.view_name
      );
    exception when others then
      raise notice 'skip %: %', r.view_name, sqlerrm;
    end;
  end loop;
end $$;
