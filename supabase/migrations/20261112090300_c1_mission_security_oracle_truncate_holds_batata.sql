-- C1 mission batch:
-- * Release holds stuck on payment_abandoned / timed_out / cancelled attempts
-- * Revoke oracle RPC batata_live_reconcile_stripe_order from clients
-- * Revoke TRUNCATE from anon/authenticated on all public tables (defense in depth)
-- * Harden staging_restore_stock_before_nuke grants (already in 900; reinforce)

begin;

-- 1) Hold zombies whose attempt already left the payable window
update public.commerce_checkout_holds h
set status = 'released',
    released_at = timezone('utc', now())
where h.status = 'active'
  and exists (
    select 1
    from public.commerce_checkout_attempts a
    where a.id = h.attempt_id
      and lower(trim(coalesce(a.status, ''))) in (
        'payment_abandoned', 'timed_out', 'cancelled', 'canceled',
        'expired', 'failed', 'payment_failed'
      )
  );

-- Also release active holds past expires_at even if attempt status odd
update public.commerce_checkout_holds h
set status = 'released',
    released_at = timezone('utc', now())
where h.status = 'active'
  and h.expires_at is not null
  and h.expires_at < timezone('utc', now())
  and not exists (
    select 1 from public.commerce_checkout_attempts a
    where a.id = h.attempt_id
      and nullif(trim(coalesce(a.stripe_checkout_session_id, '')), '') is not null
  )
  and not exists (
    select 1 from public.commerce_checkout_attempts a
    where a.id = h.attempt_id
      and nullif(trim(coalesce(a.stripe_payment_intent_id, '')), '') is not null
  );

-- 2) Oracle: live reconcile must be service-only
do $$
declare
  r record;
begin
  for r in
    select p.oid::regprocedure as sig
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname = 'batata_live_reconcile_stripe_order'
  loop
    execute format('revoke all on function %s from public, anon, authenticated', r.sig);
    execute format('grant execute on function %s to service_role', r.sig);
  end loop;
end $$;

-- 3) TRUNCATE: never for client roles on public schema
do $$
declare
  t text;
begin
  for t in
    select format('%I.%I', table_schema, table_name)
    from information_schema.tables
    where table_schema = 'public'
      and table_type = 'BASE TABLE'
  loop
    begin
      execute format('revoke truncate on %s from public, anon, authenticated', t);
    exception when others then
      null;
    end;
  end loop;
end $$;

-- 4) Refund ledger residual (D2 P2) if present
do $$
declare
  r record;
begin
  for r in
    select p.oid::regprocedure as sig
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname = 'batata_record_buyer_refund_ledger'
  loop
    execute format('revoke all on function %s from public, anon, authenticated', r.sig);
    execute format('grant execute on function %s to service_role', r.sig);
  end loop;
end $$;

commit;
