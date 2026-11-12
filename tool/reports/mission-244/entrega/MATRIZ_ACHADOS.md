# Matriz 244 / 244.1 — estado pós-fecho

Fonte draft: `matriz/MATRIZ_CONSOLIDADA_DRAFT.md` (34 rows dedupe).

| canon_id | Sev | Estado 244.1 | Prova |
|---|---|---|---|
| P0-QUOTE-HAND-MODALITY-BYPASS | P0 | FIXED_PROD | p0_probes modality_method_mismatch |
| P0-BUNDLE-CONFIRM-QUOTE-PERSIST | P0 | FIXED_PROD | cents na BD após confirm |
| P0-EXPIRE-QUEUE-EDGE-DRAIN | P0 | FIXED_PROD+DEPLOY | GC 35; residual 0 pós-94410/reconcile |
| P0-CHECKOUT-STOCK-SILENT-UI | P0 | FIXED_CODE+APK | snackbar product_details · APK 2048 |
| P0-GRAVADO-BACK-LAUNCHER | P0 | FIXED_CODE+APK | PopScope live_player · APK 2048 |
| P1-PICKUP-QUOTE-DEAD | P1 | FIXED_PROD | pickup+PUDO=299 |
| P1-NOTIF-DEEPLINK-WRONG | P1 | FIXED_CODE+APK | fleaber_notifications_inbox |
| P1-NOTIF-COPY-CONCAT | P1 | FIXED_CODE+APK | fleaber_notification_copy |
| P1-NOTIF-ORDER-PAID-MISSING | P1 | FIXED_PROD | trigger status→pago |
| P1-PI-ORDER-ATTEMPT-GAP | P1 | PARTIAL | backfill expire; mirror CPI 242 |
| P1-MONEY-STATE-CANCELADO-PAID | P1 | FIXED_PROD | 94410 → cancelado_reembolsado + heal |
| P1-PICKUP-SUBMIT-METHOD-MISMATCH | P1 | FIXED_CODE+APK | product_details / live_bag / bundle → `dpd_pickup` |
| P1-MKT-CARD-OPENS-GRAVADO | P1 | FIXED_CODE+APK | Home IndexedStack IgnorePointer + card |
| P1-HUB-VERSION-DRIFT | P1 | PREPARED_NO_PUBLISH | version.json 2048 local; **sem FTP** |
| P1-HUB-EMBED-FAIL | P1 | PREPARED_NO_PUBLISH | hub.html redirect; **sem publish** |
| H-02 dual Mensagens | P2 | FIXED_CODE+APK | ListaConversas canónico |
| H-03 topbar bell | P2 | FIXED_CODE+APK | Semantics |
| H-04 nav hitboxes | P2 | FIXED_CODE+APK | Expanded tabs |
| H-05 seek gravados | P2 | FIXED_CODE+APK | VOD scrubber overlay |
| P2-SET-ORDER-DELIVERY-HAND | P2 | FIXED_PROD | unpaid+carrier_sealed |
| P2-CARRIER-DEFAULT-S2H | P2 | FIXED_PROD | missing_modality |
| P3-PAIRING-ANON | P3 | FIXED_PROD | revoke anon |
| P3-CHAT-LAST-MESSAGE-SPOOF | P3 | FIXED_PROD | trigger restore |
| P2-GOTRUE-RECOVER | P2 | BLOCKED_HUMAN | SMTP |
| P2-STRIPE-SUCCESS-404 | P2 | PREPARED_NO_PUBLISH | `deploy/.../stripe-success/` local |
| App abre FleaHub inesperado | P1 | PARTIAL_CODE | Marketplace overlay fechado; CTA Visitar intencional; MIUI App Links não reabertos |
| Divergência gravados count | P1 | FIXED_CODE+APK | Home filtro = Hub/Profile (+cancelled) |
