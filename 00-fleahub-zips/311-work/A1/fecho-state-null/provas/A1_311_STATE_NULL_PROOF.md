# A1-311 — products.state NULL remediation (PROD)

**Project:** `bpmpkzwnrbmuqnhgdscf`  
**Migration:** `supabase/migrations/20261206120000_a1_311_products_state_null_commercial_backfill_batata.sql`  
**Applied:** 2026-12-06 ~10:32 UTC (Europe/Lisbon)  
**NOT applied / NOT tested:** `fxdknzrqjenzqcvnwqqq` (NO-GO)

## What `products.state` is

Physical **condition** vocab (`Novo | Muito bom | Bom | Satisfatório | Com Defeito`), canonicalized by `batata_canonicalize_product_state`.  
Commercial listing legitimacy uses `is_draft` / `is_sold` / `list_on_marketplace` / `available_for_live` — those flags were **not** rewritten.

## Policy (no blind one-state force)

| Cohort | Action |
|--------|--------|
| `list_on_marketplace=true` | SET via seller modal non-null `state` |
| `is_sold=true` | SET via seller modal non-null `state` |
| unpublished non-draft with seller mode | SET via seller modal |
| pure draft (`is_draft` ∧ ¬`list_on_marketplace`) | KEEP NULL (form allows) |
| live-only / unpublished with **no** seller mode | KEEP NULL (no legitimate signal) |
| fill-cohort failing `batata_products_owner_guard` price/title | KEEP NULL (would require mutating price/title) |

## Counts

| Metric | Before | After |
|--------|--------|-------|
| products total | 267 | 267 |
| `state IS NULL` | **170** | **51** |
| `state` set | 97 | 216 |
| listed still NULL | 54 (pre) | **0** |
| sold still NULL | 6 (pre) | **0** |
| rows filled | — | **119** |

## Residual NULL = 51 (justified — not blind leave)

| Reason | n | Why legitimate |
|--------|---|----------------|
| `pure_draft_form_allows_null` | 37 | Seller form does not require condition on drafts |
| `unpublished_c3_audit_no_seller_mode` | 12 | C3_AUDIT rogue/temp rows; seller has zero non-null states |
| `live_only_no_seller_mode` | 1 | Live-only demo; no seller modal condition |
| `owner_guard_price_title_blocked` | 1 | Unpublished archive `price=0`; UPDATE would raise `invalid_product_price` |

**C3 reading:** residual ≠ 0 because drafts/no-signal/guard-blocked rows were intentionally preserved. Marketplace-listed and sold commercial surfaces are clean (`listed_null=0`, `sold_null=0`).

## Evidence files

- `A1_311_STATE_NULL_BEFORE.json`
- `A1_311_STATE_NULL_AFTER.json`
- apply script: `tool/reports/mission-311/A1/_scripts/a1_311_state_null_apply.py`

## Coordination

- Timestamp **after** A2 `20261206103000_a2_311_revoke_anon_truncate_…` — no order conflict.
- PROD only.
