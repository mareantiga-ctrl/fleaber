# Plano APPLY PROD — 247 (aguarda GO explícito)

## Pré-requisitos
- [ ] Backup WALG / dump funções `batata_*` + amostra orders/holds
- [ ] CredMan `FleaberStripeSecretTest` (ou GO probe RO)
- [ ] Staging ou Docker UP para smoke pré-PROD (recomendado)
- [ ] Sem lives de teste activas

## Ordem (246 + 247)
1. `20261113094600` held_qty + CHECK (+ heal holds zombies no ficheiro)
2. `20261113094601` no_reopen + delivery paid gate
3. `20261113094602` begin + revalidate delivery
4. `20261113094603` storage allowlist PROD
5. `20261113094604` pago+refund guard (**sem** heal dados)
6. `20261113094700` bag dismiss + empty
7. `20261113094701` notif dedupe
8. `20261113094702` attempt mirror RPC (dry_run default)
9. `20261113094703` pago requires amount_paid_cents guard

## Pós-APPLY testes
1. `sql_regression_247_bag_finance.sql` em staging
2. Pickup + PUDO begin smoke Stripe TEST
3. Hand / S2H / abandon checkout
4. Concurrent holds + webhook replay
5. Hub marketplace sellable > 0
6. Saco: cancel ×2, empty, dismiss expired, paid→Encomendas
7. Encomendas abre em Comprado

## Heals dados (GO separado, um UUID de cada vez)
Ver `../a1_heal_scripts_dryrun.sql` + `batata_commerce_mirror_attempt_from_order(id, false)` só após Stripe RO.

## Rollback
Ver `ROLLBACK.md`.
