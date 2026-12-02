# Índice de testes — 243 C6 cego

| Script | Provas | Notas |
|--------|--------|-------|
| `SCRIPTS/prod_hunt_243_blind.py` | `PROVAS/prod_hunt_243_blind.json` | F-001…012 + client_exec grants |
| `SCRIPTS/prod_hunt_243b.py` | `PROVAS/prod_hunt_243b.json` | Admin/IDOR/refund/tip/storage/priv |
| `SCRIPTS/prod_hunt_243c_freeship.py` | `PROVAS/prod_hunt_243c_freeship.json` | P0 quote/begin free-ship |
| `SCRIPTS/prod_hunt_243d_idor.py` | `PROVAS/prod_hunt_243d_idor.json` | PII/guest/delivery/chat/hub |
| `SCRIPTS/prod_hunt_243e_recheck.py` | `PROVAS/prod_hunt_243e_recheck.json` | F-023b + cleanup + recover |
| `SCRIPTS/schema_probe.py` | stdout | colunas holds/chats |

Todos os scripts usam CredMan/`live_ops_production.env` via `tool/run_zip144_2_stripe_e2e_prod.py`. **Sem** charge Stripe; attempts QA abandonados/cancelados.
