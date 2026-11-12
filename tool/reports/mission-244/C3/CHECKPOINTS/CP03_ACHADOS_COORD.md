# CP03 — Achados coordenador (ainda FASE1 cega)

1. Baseline 13,25€ Ana Marques **CONFIRMADA** BD: `d896fe22` pago, hand, dpd_service null, PI+CS, ops_stripe_mode=test  
2. Begin mão **PASS** agora (caac103e… dpd_service null) — contraste com falha histórica conhecida só na Fase3  
3. `verify_cron` **ok:true**  
4. Notificações ligadas ao order 1325: só `reservation_pending_*` — **sem** `order_paid_*` no dedupe do order (investigar B/D)  
5. APK 2047 / Hub 237  

Subagentes A–E a correr. Sem ler 239–242 ainda.
