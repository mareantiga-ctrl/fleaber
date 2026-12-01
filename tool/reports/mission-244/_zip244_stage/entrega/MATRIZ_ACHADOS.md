# Matriz 244 — estado pós-correção

Fonte draft: `matriz/MATRIZ_CONSOLIDADA_DRAFT.md` (34 rows dedupe).

| canon_id | Sev | Estado 244 | Prova |
|---|---|---|---|
| P0-QUOTE-HAND-MODALITY-BYPASS | P0 | FIXED_PROD | p0_probes modality_method_mismatch |
| P0-BUNDLE-CONFIRM-QUOTE-PERSIST | P0 | FIXED_PROD | cents na BD após confirm |
| P0-EXPIRE-QUEUE-EDGE-DRAIN | P0 | FIXED_PROD+DEPLOY | GC 35; open residual 2 (com Stripe) |
| P0-CHECKOUT-STOCK-SILENT-UI | P0 | FIXED_CODE | snackbar product_details |
| P0-GRAVADO-BACK-LAUNCHER | P0 | FIXED_CODE | PopScope live_player |
| P1-PICKUP-QUOTE-DEAD | P1 | FIXED_PROD | pickup+PUDO=299 |
| P1-NOTIF-DEEPLINK-WRONG | P1 | FIXED_CODE | fleaber_notifications_inbox |
| P1-NOTIF-COPY-CONCAT | P1 | FIXED_CODE | fleaber_notification_copy |
| P1-NOTIF-ORDER-PAID-MISSING | P1 | FIXED_PROD | trigger status→pago |
| P1-PI-ORDER-ATTEMPT-GAP | P1 | PARTIAL | backfill no expire; mirror CPI 242 |
| P1-MONEY-STATE-CANCELADO-PAID | P1 | OPEN | sem mutate histórico |
| P1-PICKUP-SUBMIT-METHOD-MISMATCH | P1 | OPEN_APP | auditar submit Flutter (fora SQL) |
| P1-MKT-CARD-OPENS-GRAVADO | P1 | OPEN | hit-test residual |
| P1-HUB-VERSION-DRIFT | P1 | BLOCKED_PUBLISH | precisa GO Hub |
| P1-HUB-EMBED-FAIL | P1 | BLOCKED_PUBLISH | hub.html |
| H-02 dual Mensagens | P2 | FIXED_CODE | ListaConversas canónico |
| H-03 topbar bell | P2 | FIXED_CODE | Semantics |
| H-04 nav hitboxes | P2 | FIXED_CODE | Expanded tabs |
| H-05 seek gravados | P2 | FIXED_CODE | VOD scrubber overlay |
| P2-SET-ORDER-DELIVERY-HAND | P2 | FIXED_PROD | unpaid+carrier_sealed |
| P2-CARRIER-DEFAULT-S2H | P2 | FIXED_PROD | missing_modality |
| P3-PAIRING-ANON | P3 | FIXED_PROD | revoke anon |
| P3-CHAT-LAST-MESSAGE-SPOOF | P3 | FIXED_PROD | trigger restore |
| P2-GOTRUE-RECOVER | P2 | BLOCKED_HUMAN | SMTP |
| P2-STRIPE-SUCCESS-404 | P2 | BLOCKED_PUBLISH | rota Hub |
| App abre FleaHub inesperado | P1 | PARTIAL | perfil público já nativo; CTA Visitar intencional; MIUI App Links não reabertos |
| Divergência gravados count | P1 | FIXED_CODE | Home filtro = Hub/Profile (+cancelled) |
