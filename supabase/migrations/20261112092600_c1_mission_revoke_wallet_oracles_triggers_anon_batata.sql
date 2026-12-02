-- C1: wallet financial oracles + wallet/tip triggers must not be PostgREST-callable by anon.
-- Callers are other SECURITY DEFINER SQL (owner rights). Reversible via GRANT.

begin;

revoke all on function public.batata_order_wallet_net_disbursed_eur(uuid)
  from public, anon, authenticated;
grant execute on function public.batata_order_wallet_net_disbursed_eur(uuid)
  to service_role;

revoke all on function public.batata_order_wallet_remaining_eur(orders)
  from public, anon, authenticated;
grant execute on function public.batata_order_wallet_remaining_eur(orders)
  to service_role;

revoke all on function public.batata_live_tip_broadcast_message()
  from public, anon, authenticated;

revoke all on function public.batata_wallet_order_status_trigger()
  from public, anon, authenticated;

revoke all on function public.batata_wallet_review_trigger()
  from public, anon, authenticated;

commit;
