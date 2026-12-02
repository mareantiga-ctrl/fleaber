# Rollback 246

## SQL
Reverter funções a partir do backup pré-apply ou migrations 94410/93100/207/91300:
- `batata_product_held_qty` ← 207
- `batata_orders_guard_no_reopen_cancelled` ← 170000
- delivery setters ← 93100
- `checkout_begin` ← 94400
- `checkout_revalidate` ← 91300
- `batata_dispute_proof_url_ok` ← 230000
Drop trigger `trg_batata_orders_guard_pago_with_refund`.
Drop constraint `commerce_checkout_holds_active_unreleased_chk` se bloquear.

## Flutter
`git revert` do commit 246.

## Hub/APK
Sem publish nesta missão — N/A.
