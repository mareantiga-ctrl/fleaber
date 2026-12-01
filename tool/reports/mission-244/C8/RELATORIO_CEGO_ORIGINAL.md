# RELATÓRIO CEGO ORIGINAL — C8 Missão 243

**Congelado antes de COMPARACAO_HISTORICA.**  
Baseline operacional: PROD read-only + código repo. Sem mutações intencionais de negócio (nota: claim/unlock pontual documentado em BLOQUEIOS).

## Veredicto cego

**NO-GO / STOP SEM GO** — falha sistémica de compensação na fila de expire + estado monetário terminal ambíguo.

## Achados (P0–P3)

### C8-243-N01 — P0 · Fila `commerce_checkout_expire_queue` não drenada
- **35** rows `processed_at=null`, reason `needs_stripe_terminal_reconcile`, desde ~08:11Z.
- Amostra: attempts já **`timed_out`**, **sem** PI/session.
- `batata_expire_queue_claim` funciona (service_role) ⇒ Edge `reconcile_stale_checkouts` **não está a consumir** a fila apesar de `enabled=true` `*/5`.
- Provas: `PROVAS/RO29_*`, `RO30_*`, `RO31_*`, `RO32_*`.

### C8-243-N02 — P1 · Order `cancelado` com dinheiro + refund + attempt timed_out
- id `9c08edb4-…`: `amount_paid_cents=1061`, `pi_…`, `re_…`, modality S2S, **stock_units_applied null**, hold **released** (não consumed), attempt **timed_out** sem PI.
- Invariante I-PAY-01 / I-STOCK-01 quebrados; overload de `cancelado`.
- Provas: `RO12`, `RO18`, `RO21`–`RO27`, `RO22` holds.

### C8-243-N03 — P1 · Gap dual-write Stripe IDs order↔attempt
- Order tem PI; attempt null no mesmo checkout — casa com comentário CPI mirror e migração 935 (olhar order).
- Sem espelho, expire/queue tomam decisões erradas (histórico) ou deixam órfãos.

### C8-243-N04 — P2 · Falta GC de queue para terminais sem Stripe
- Rows eternas para attempts já timed_out sem IDs; mesmo se Edge voltar, classify sem PI é buraco.

### C8-243-N05 — P2 · Observabilidade cron “OK” ≠ eficácia
- `batata_verify_cron_jobs` ok; edge_job_config enabled; fila estagnada — gate falso-positivo.

### Fechados / não reproduzidos nesta ronda (prova independente)
- Zombie holds expired: **0**.  
- Stale `payment_processing` expired: **0**.  
- Quote S2S sem PUDO: **400**.  
- Legacy pickup=0: **não** (400).  
- Census s2s∧pudo null activo: **0**.

## Hipóteses exploradas

| Hipótese | Resultado cego |
|----------|----------------|
| Pagamento após release stock | Plausível via N02 (paid sem consume) |
| Last-item race | Mitigado FOR UPDATE; não provado oversell |
| Sessão Stripe vs expire | Queue path; Edge não drena |
| Webhooks fora de ordem | Idempotência presente; não retestado LIVE |
| Retries duplicados | claim incrementa attempt_count; Edge ausente |
| Divergência Android/Hub | begin dual-key no SQL actual |
| Recuperação pós-interrupção | **Falhou** na fila expire |

## Subagentes

Relatórios em `SUBAGENTES/A`–`E` (síntese alinhada a esta congelagem).
