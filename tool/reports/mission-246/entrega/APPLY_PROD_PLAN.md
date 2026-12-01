# Plano de aplicação PROD — 246 (aguarda GO)

## Ordem
1. Backup: `pg_dump` schema functions+orders holds sample; FTP Hub se republicar.
2. Apply SQL (transação / migration runner):
   - `20261113094600_…held_qty…`
   - `20261113094601_…no_reopen…`
   - `20261113094602_…begin_delivery…`
   - `20261113094603_…storage…`
   - `20261113094604_…pago_refund…`
3. `notify pgrst` (já no SQL).
4. **Não** correr heal `pago`+refund sem GO dados (ver 94604 comentário).
5. Build APK **2049** + Hub web (só com GO publish separado).
6. Smoke: Pickup checkout TEST; Hub marketplace; dispute proof URL PROD.

## Riscos
- 94602 substitui `checkout_begin` completo — regressão possible em hand/carrier.
- 94600 CHECK holds: falha se ainda existirem zombies (heal antes no mesmo ficheiro).
- 94604: triggers em INSERT/UPDATE orders — validar Stripe webhook finalize path (GUC se necessário).

## Rollback
Ver `ROLLBACK.md`.
