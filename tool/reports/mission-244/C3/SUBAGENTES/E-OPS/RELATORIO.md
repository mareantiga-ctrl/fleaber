# RELATÓRIO — SUBAGENTE E (Ops/Cron/Migrações) — C3-243

**At:** 2026-11-12T15:42–15:46Z  
**Project:** `bpmpkzwnrbmuqnhgdscf` (PROD)  
**Harness:** `fleaber/tool/run_zip144_2_stripe_e2e_prod.py`  
**Regra:** auditoria CEGA (sem ler 239–242). Sem alterar `cron.job`. Sem inventar PASS.

## Veredicto

**PASS COM AVISO** — PASS=5 | PASS COM AVISO=2 | FAIL=0 | BLOCKED=0

Avisos: (E04) ledger `schema_migrations` app inacessível apesar de fingerprints PROD OK; (E07) PITR/backup schedule não observável com APIs disponíveis.

## Matriz

| ID | Área | Check | Status |
|----|------|-------|--------|
| E01 | cron | `cron.job` + `batata_verify_cron_jobs` | **PASS** |
| E02 | cron | invoke controlado expire/stale/payouts | **PASS** |
| E03 | edge | health ≠ platform 404 | **PASS** |
| E04 | migrations | 93300–93600 local + FP PROD | **PASS COM AVISO** |
| E05 | post_revoke | buyer quote/begin | **PASS** |
| E06 | observability | holds/lives/pp zombies | **PASS** |
| E07 | backups | read-only sem secrets | **PASS COM AVISO** |

## 1) Cron

- **6 jobs** activos em `cron.job` (`PROVAS/01_cron_jobs.json`):
  - 1 `fleaber_expire_guaranteed_e82` `*/10`
  - 2 `batata-livekit-egress-cleanup` hourly
  - 3 `batata-ops-health` `:15`
  - 7 `batata_expire_stale_commerce_checkouts` `*/10`
  - 10 `reconcile_stale_checkouts` `*/5`
  - 11 `reconcile_pending_payouts` `*/5`
- `batata_verify_cron_jobs()` → `ok=true` para os 3 esperados (7/10/11) — `PROVAS/02_*.json`
- Run details recentes jobs 7/10/11: **succeeded** — `PROVAS/03_*.json`
- Invokes controlados (SQL, **sem** mutar `cron.job`) — `PROVAS/04_*.json`:
  - expire: `scanned=0`
  - stale: `request_id=543`
  - payouts: `request_id=544`

## 2) Edge health (≠ platform 404)

| Function | HTTP | Interpretação |
|----------|------|----------------|
| `stripe-webhook` | 400 | vivo (`missing_signature`) |
| `create-payment-intent` | 400 | vivo (`Missing payment metadata`) |
| `refund-order` | 404 | **app** `Encomenda não encontrada` (≠ `NOT_FOUND` platform); vazio/`p_order_id` → 400 |
| `reconcile-stale-checkouts` | 401 | vivo (`forbidden` sem service) |
| `reconcile-pending-payouts` | 401 | vivo (`forbidden` sem service) |

Provas: `05_edge_health.json`, `11_deepen_begin_refund.json`, `12_begin_with_payment_rail.json`.  
Nota: aliases underscore/`batata-*` devolvem platform `NOT_FOUND` — os nomes canónicos com hífen é que existem.

## 3) Migrações 93300–93600

- Ficheiros locais presentes (4/4) — `PROVAS/06_*.json`
- Fingerprints PROD: **93300/93400/93500/93600 = match** — `PROVAS/07_*.json`
- `supabase_migrations.schema_migrations`: **não existe**
- `auth.schema_migrations`: só GoTrue versions; sem 93300–93600 — `PROVAS/13_*.json`
- Status: **PASS COM AVISO** — ver `DRIFT.md`

## 4) Regressão pós-REVOKE (buyer quote/begin)

- Quote hand: HTTP **200**, cents **0**
- Begin sem `p_payment_rail`: PostgREST `PGRST202` (assinatura exige rail) — não é revoke
- Begin com `p_payment_rail=stripe`: HTTP **200**, `ok=true`, `checkout_attempt_id` criado
- Cleanup: attempts → `timed_out`; orders → `cancelado` (`PROVAS/14_*.json`)

## 5) Observabilidade

```
holds_active=4
holds_active_expired=0
attempts_payment_processing_stale=0
pp_zombies_no_stripe=0
lives_active_or_live=0
expire_queue_open=35   ← backlog na fila (sem PP stale actual)
```

Prova: `PROVAS/09_observability_counts.json`

## 6) Backups / recuperação

Observáveis SQL only: `pg_is_in_recovery=false`, DB `39 MB`, `pg_cron`+`pg_net`, `storage.buckets=3`.  
PITR/schedule: **não** comprovado (PROD `bpmpkzwnrbmuqnhgdscf` ausente do token MCP org actual).  
Status: **PASS COM AVISO** — `PROVAS/10_*.json`

## Artefactos

- `RELATORIO.md` (este)
- `MATRIZ.csv`
- `DRIFT.md`
- `PROVAS/*.json` (00–14)
- Scripts: `SCRIPTS/e_ops_c3_243_probe.py` (+ deepen/begin/cleanup)
