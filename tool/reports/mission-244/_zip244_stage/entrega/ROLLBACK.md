# Rollback 244

## SQL

Reaplicar defs anteriores:

| Função | Origem |
|--------|--------|
| quote shipping | `91200` / pré-94400 (reabre portes 0) |
| bundle confirm | `93400` sem GUC (reabre wipe) |
| expire | `93500` sem GC |
| pairing grants | restaurar GRANT anon (não recomendado) |

Preferir hotfix forward.

## Edge

Redeploy `reconcile-stale-checkouts` da revisão pré-244.

## Flutter

Reverter ficheiros listados em `CORRECOES.md` no working tree / rebuild.
