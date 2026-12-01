# CHECKPOINT 1 — Blind probes (pré-histórico)

at: 2026-11-12
rule: ainda SEM leitura de 239–242

## PROD read-only

| Probe | Resultado |
|-------|-----------|
| zombie holds expired | 0 |
| stale payment_processing expired | 0 |
| quote S2S+delivery_point_ref | 200 / 299 |
| quote S2S sem PUDO | 400 |
| legacy pickup cents | 400 (não 0) |
| s2s null pudo (orders) | 0 |
| cancelado ∧ amount_paid>0 | **1** (9c08edb4…) |
| active holds | 4 (expires futuros — in-flight) |
| expire queue open | query colunas frágil; revalidar |

## Código (migrations repo, não relatório)

- `20261112090100` / `93500`: expire já NÃO trata status sozinho como Stripe; 935 olha PI/cs na **order**.
- `20261112090200`+: begin aceita `delivery_point_ref`∨`point_ref` + coerce provider.
- CPI comenta mirror cs_ no attempt (ZIP 242 no comentário de código — evidência de ficheiro, não de ZIP auditor).

## Hipótese activa

**H-PAY-EXPIRE-01:** PI escrito na `orders` sem espelho no `attempt` → expire directo (pré-935) ou fila; ordem pode ficar `cancelado` com `amount_paid_cents`+refund; `stock_units_applied` null; attempt `timed_out` sem PI.

## Next

Aguardar/compilar SUBAGENTES A–E; testes isolados; congelar RELATORIO_CEGO_ORIGINAL; só depois COMPARACAO_HISTORICA.
