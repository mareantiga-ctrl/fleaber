# Diário das rondas (fase cega)

## R0 — Baseline
- Confirmado `pubspec 1.0.0+2048`, Hub `version.json` 2048 / stamp 244.2.
- MCP Supabase **sem** projecto PROD; acesso SQL via CredMan `FleaberProdPostgres`.
- Hipóteses iniciais: allowlists erradas, grants money, DPD/Stripe dualismo, expire/stock races, paths Hub, Edge abertas.

## R1 — Superfícies HTTP Hub
- `/fleahub/` + assets 200; `/fleahub/hub.html` e `/fleahub/stripe-success/` **404**.
- `/hub.html` e `/stripe-success/` na raiz **200**.
- → F002.

## R2 — Edge anon
- Money/DPD/ops → 401/403.
- `send-sms-bulkgate` 200 com erro de headers (contrato GoTrue) — não escalado a falha.
- `ps-pairing-claim` 400 invalid_code (endpoint público intencional).

## R3–R5 — SQL segurança
- 0 tabelas sem RLS; stream keys revogados; admin RPCs com `batata_is_admin`.
- **F001:** 6 funções com allowlist **só** `fxdknzrqjenzqcvnwqqq`.
- Hub JS contém staging+prod.
- Flags DPD `enabled=true` vs notas OFF.
- ops_env activa 6+ dias.

## R6–R8 — Money guards / refund / ops
- UPDATE orders em colunas financeiras **mitigado** por triggers money/paid.
- Partial refund buyer só após oferta seller.
- Expire queue 37 due aparentes → depois clarificado como tombstones processados.

## R9–R11 — Expire/holds/pago integrity
- Cron expire/reconcile a suceder.
- 70 holds em timed_out estão `released`.
- 8 holds `status=active` com anomalias; pago sem Stripe ids.

## R12–R15 — Classe stock zombi (saturação nesta classe)
- **F004:** `status=active` + `released_at` set (7 linhas); `batata_product_held_qty` filtra `status='active'` + `expires_at>now()` **sem** `released_at IS NULL`.
- Observado **1** zombi ainda dentro da TTL a afectar held_qty (+1 unidade).
- Causa exacta do caminho que escreve `released_at` sem `status=released` **não isolada** (funções canónicas setam ambos) — estado e impacto confirmados.

## Pós-cego
- Comparação histórica keyword + README zips 239–244.2.
- Embalagem ZIP sem secrets.
