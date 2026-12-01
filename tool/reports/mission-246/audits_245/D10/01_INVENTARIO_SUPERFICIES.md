# Inventário das superfícies investigadas

| Superfície | Método | Resultado sintético |
|------------|--------|---------------------|
| Baseline APK/Hub/PROD | pubspec, HTTP `version.json`, CredMan identity | 2048 / 244.2 / PROD OK |
| FleaHub HTTP paths | GET/curl | index/assets OK; hub.html+stripe-success sob `/fleahub/` 404 |
| Hub `main.dart.js` | download + extract hosts | PROD+staging hosts; JWT staging embutido |
| Edge Functions (26) | POST anon | maioritariamente 401/403; SMS hook 200 por contrato GoTrue |
| REST anon | PostgREST + anon público | `[]` em orders/wallets/profiles/notifs |
| RLS tables | SQL `pg_class` | 0 tabelas public sem RLS |
| Grants money/admin | `has_function_privilege` | admin gated; raffle anon grant residual |
| Dispute/chat URL guards | `pg_get_functiondef` | **só staging host** |
| Orders money UPDATE | policies + triggers | guards money/paid presentes |
| Profiles admin escalation | trigger `guard_user_type` | JWT não promove |
| Lives stream_key | column privileges | revoked |
| Feature flags DPD | tabela + Edge source | dualismo BD vs env |
| ops_env_sessions | SQL | 1 sessão activa test/qa 6d+ |
| Expire queue / cron | SQL + job_run_details | cron OK; tombstones 37; holds zombis |
| Holds / held_qty | SQL + def função | P1 overhold na TTL |
| Checkout attempts | SQL | timed_out/abandoned; 1 processing |
| LRR pending | SQL | 5 pending antigos |
| Wallet tip RPC | def | auth+balance checks |
| Partial refund dispute | def | exige oferta seller |
| DPD expedition weight | código Edge | body.weight_kg fallback |
| Pairing claim | Edge+ACL | service RPC; edge pública rate-limited |
| Storage buckets | SQL | chat_media public (catálogo); fleaber_private private |
| Auth recover | código | redirect allowlist |
| robots/.env públicos | HTTP | .env 404 |
| Active lives | SQL | 0 |
| APK 2048 ficheiro | filesystem | não encontrado no repo |

**Não testado / bloqueado:** Stripe LIVE charge, DPD create comercial, UI Android device, login QA E2E completo, mutação staging isolada.
