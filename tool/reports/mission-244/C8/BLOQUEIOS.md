# Bloqueios — Missão 243 C8

| ID | Tipo | Nota |
|----|------|------|
| BLK-01 | POLICY | Sem Stripe LIVE / DPD comercial / mutações de código / deploy |
| BLK-02 | SCOPE | P0-A/B/C do 242 não retestados e2e nesta ronda |
| BLK-03 | OPS | Probe `batata_expire_queue_claim` + `mark_error` (unlock) — micro-mutação de fila documentada em PROVAS/RO33; sem alterar orders/stock de negócio |
| BLK-04 | TOOLING | Subagentes explore A–E em background; relatórios A–E sintetizados no orchestrator a partir de código+provas |
| BLK-05 | MCP | Projeto Fleaber PROD não listado no MCP Supabase da sessão — REST via `live_ops_production.env` |

Nenhum bloqueio impediu a entrega do ZIP; reforçam **NO-GO**.
