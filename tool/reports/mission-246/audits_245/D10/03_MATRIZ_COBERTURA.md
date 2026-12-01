# Matriz de cobertura

| Domínio | Cobertura | Profundidade | Notas |
|---------|-----------|--------------|-------|
| Auth / sessão | Média | Código + Edge recover | Sem brute-force contas |
| RLS / grants | Alta | SQL PROD | Advisors MCP indisponíveis PROD |
| Pagamentos Stripe | Média-Alta | Código CPI/webhook + sticky ops | Sem charge LIVE |
| Wallet / tips / refund | Média | Defs RPC + grants | Sem E2E wallet |
| Stock / reservas / holds | Alta | SQL estado + defs | P1 zombi |
| DPD / portes | Média | Flags + Edge + quote SQL | Create comercial OFF |
| Live / Mux / keys | Média | Privs + lives recentes | Sem go-live |
| Hub web | Alta | HTTP + JS hosts | Paths 404 |
| Mensagens / disputes URLs | Alta | Guard defs | Staging-only |
| Notificações | Baixa-Média | Policies + anon REST | |
| Meta / PS Face | Baixa | Pairing edge + LRR | Parser não retestado |
| Android UI | Baixa | Baseline versão só | Device não exercitado |
| Conta / GDPR | Baixa | delete-test-account 404 | |
| Cron / ops | Alta | job + runs + queue | |

Legenda: saturação ≠ cobertura total.
