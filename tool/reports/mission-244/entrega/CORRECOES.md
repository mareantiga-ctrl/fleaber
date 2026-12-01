# Correções por ficheiro — ZIP 244

## SQL (aplicado PROD)

- `supabase/migrations/20261112094400_c1_244_quote_hand_modality_mismatch_batata.sql`
- `supabase/migrations/20261112094401_c1_244_bundle_confirm_quote_persist_batata.sql`
- `supabase/migrations/20261112094402_c1_244_expire_queue_gc_batata.sql`
- `supabase/migrations/20261112094403_c1_244_pickup_quote_is_pickup_batata.sql`
- `supabase/migrations/20261112094404_c1_244_grants_chat_pairing_batata.sql`

## Edge (deployado PROD)

- `supabase/functions/reconcile-stale-checkouts/index.ts`

## Flutter (código local — APK não publicado)

- `lib/utils/fleaber_notifications_inbox.dart` — H-01
- `lib/utils/fleaber_fcm_service.dart` — H-01/H-02
- `lib/utils/fleaber_notification_copy.dart` — copy
- `lib/lista_conversas_widget.dart` — H-02/H-04
- `lib/home_page/home_page_widget.dart` — H-03/H-04
- `lib/fleaber_live_player/fleaber_live_player_widget.dart` — Back + H-05
- `lib/widgets/mux_hls_player.dart` / `live_hls_viewer.dart` — seek
- `lib/product_details/product_details_page_widget.dart` — snackbar stock
- `lib/widgets/home_live_feed_grid.dart` — filtro gravados

## Ops tooling

- `tool/reports/204-fecho/pg_credman.py` — pooler `aws-1-eu-west-1` (IPv6-only db host)

## HEAD git (branch actual)

`e33cf7e` (working tree com alterações 244 não commitadas por pedido)
