# Rollback 247

## Migrations
- Reverter funções para definição pré-947xx / pré-946xx a partir de dump pré-APPLY.
- Triggers: `trg_batata_orders_guard_pago_with_refund`, `trg_batata_orders_notify_reservation` — dropar e recriar versão anterior.
- RPCs novas: `DROP FUNCTION` dismiss/empty/mirror se necessário.

## App
- Reverter commit 247; reinstalar APK anterior; republish Hub stamp anterior.

## Heals
- Heals são one-way status flips — restaurar de backup row-level se errados.
- Nunca re-cobrar / re-refund automático no rollback.
