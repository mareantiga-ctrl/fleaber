-- Mission 270 — revoke anon/PUBLIC EXECUTE on dangerous SECDEF RPCs without authz.
-- Keep intentional public helpers (resolve_handle, hub_reviews_*, flag_enabled, etc.).

begin;

-- Side-effect / ops / OCR / guards
revoke all on function public.rls_auto_enable() from public, anon, authenticated;
grant execute on function public.rls_auto_enable() to service_role;

do $$
declare
  r record;
  names text[] := array[
    'batata_ingest_ocr_reservation',
    'batata_ingest_ocr_reservation_v2',
    'batata_ps_panel_log',
    'batata_orders_assert_live_coherence',
    'batata_maybe_fomo_last_unit',
    'batata_order_blocks_dpd_create',
    'seller_trade_guard_order_insert',
    'seller_trade_guard_product_write',
    'seller_trade_profiles_guard_status',
    'batata_product_bundles_guard_write',
    'batata_commerce_checkout_revalidate'
  ];
  n text;
begin
  foreach n in array names
  loop
    for r in
      select pg_get_function_identity_arguments(p.oid) as args
      from pg_proc p
      join pg_namespace ns on ns.oid = p.pronamespace
      where ns.nspname = 'public' and p.proname = n
    loop
      execute format(
        'revoke all on function public.%I(%s) from public, anon, authenticated',
        n,
        r.args
      );
      execute format(
        'grant execute on function public.%I(%s) to service_role',
        n,
        r.args
      );
    end loop;
  end loop;
end $$;

notify pgrst, 'reload schema';

commit;
