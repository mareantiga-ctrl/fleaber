# A1 — Environment map + test-project backup/isolate plan (Mission 310)

**NO-GO.** No delete of the test project without owner. No secrets in ZIPs.

## 1. Real vs test (confirmed 2026-12-02)

| Role | Ref | How this agent reaches it |
|---|---|---|
| **Authorized production** | `bpmpkzwnrbmuqnhgdscf` | CredMan `FleaberProdPostgres` → pooler `postgres.bpmpkzwnrbmuqnhgdscf` · `tool/live_ops_production.env` |
| **Test / staging (isolate)** | `fxdknzrqjenzqcvnwqqq` | Hardcoded historical default in app source; **not** for delivery; MCP may not list it |
| MCP-visible other | `xmtzkvtnxnbxodjtxcbn` (INACTIVE “Fleaber”), `nwhmxvndnhufzsclkuwl`, `juebwvhdkkmnqoxgucxm` | **Not** Fleaber prod — never fall back |

Stripe inside prod: **TEST** for commerce until GO. CredMan: `FleaberStripeSecretTest` **MISSING**; `FleaberStripeSecretLive` present (RO only this round). DPD: QA / commercial OFF.

## 2. Env for migrations / edges / auditors

| Work | Env rule |
|---|---|
| Migrations apply | **Only** `bpmpkzwnrbmuqnhgdscf` via CredMan/pooler or linked CLI with explicit prod ref |
| Edge deploy | `tool/deploy_edge_functions_safe.ps1 -ProjectRef bpmpkzwnrbmuqnhgdscf -Functions …` (+ drift guard for webhook/refund/connect) |
| Auditors RO | CredMan `FleaberProdPostgres` or `FleaberC3AuditorRo` · `default_transaction_read_only=on` |
| App/Hub delivery | `FLEABER_ENV=production` + URL + anon dart-defines (see `A1_A3_DART_DEFINE_ANNOUNCE.md`) |
| Local Flutter without defines | May hit test project — **not** a delivery artifact |

## 3. Test project — backup then isolate (no delete)

### 3.1 Backup (before isolate)

1. Owner confirms CLI/token that can see `fxdknzrqjenzqcvnwqqq` (this MCP account may not).
2. Logical dump (schema + data) to an **offline** encrypted store — not `00-fleahub-zips`, not git:
   - `supabase db dump --project-ref fxdknzrqjenzqcvnwqqq` (or pg_dump via pooler if CredMan target added as `FleaberTestPostgres` — **do not invent**; create only with owner).
3. Record SHA256 of dump + timestamp Europe/Lisbon in an internal note (no passwords).
4. Snapshot Edge function list + secrets **names only**.

### 3.2 Isolate (after backup)

1. Pause / restrict Auth providers that accept real emails if any.
2. Rotate anon/service keys on the **test** project only after all delivery builds stop pointing at it (post A3 cutover).
3. Block network from production Hub FTP / store listing to test URLs.
4. Leave project **alive** for archaeology; mark dashboard name `FLEABER-TEST-ISOLATED-DO-NOT-DELIVER`.
5. Optional: deny non-owner API keys; keep read-only auditor key if needed.

### 3.3 Explicit non-actions

- **No** `supabase projects delete`
- **No** mass TRUNCATE on prod
- **No** copying test DB over prod
- **No** putting dump files in public ZIPs

## 4. Silent fallback removals (A1 scope this round)

| Item | Action |
|---|---|
| `lib/backend/supabase/supabase.dart` | `String.fromEnvironment` + refuse production without defines |
| `supabase/functions/stripe-webhook/README.md` | Prod + safe deploy only; no staging deploy recipe |
| `tool/deploy_edge_functions_safe.ps1` | Refuse empty / unknown ProjectRef |

Still open for C1/A3: scrub any other bake scripts that ship without defines; isolate test project physically after backup.
