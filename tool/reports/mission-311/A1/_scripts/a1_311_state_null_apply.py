#!/usr/bin/env python3
"""A1-311: apply products.state NULL commercial-legitimate backfill on PROD + proof."""
from __future__ import annotations

import json
import sys
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import cred_pg  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
PROVAS = ROOT / "provas"
PROVAS.mkdir(parents=True, exist_ok=True)
# .../tool/reports/mission-311/A1/_scripts → repo root = parents[5]
MIG = (
    Path(__file__).resolve().parents[5]
    / "supabase"
    / "migrations"
    / "20261206120000_a1_311_products_state_null_commercial_backfill_batata.sql"
)

BEFORE_SQL = """
SELECT
  count(*)::int AS total,
  count(*) FILTER (WHERE state IS NULL)::int AS state_null,
  count(*) FILTER (WHERE state IS NOT NULL)::int AS state_set
FROM public.products
"""

COHORT_SQL = """
WITH seller_mode AS (
  SELECT seller_id, mode() WITHIN GROUP (ORDER BY state) AS mode_state
  FROM public.products
  WHERE state IS NOT NULL
  GROUP BY seller_id
)
SELECT
  count(*) FILTER (
    WHERE coalesce(list_on_marketplace,false)=true
  )::int AS listed_null,
  count(*) FILTER (
    WHERE coalesce(is_sold,false)=true
      AND coalesce(list_on_marketplace,false)=false
  )::int AS sold_null,
  count(*) FILTER (
    WHERE coalesce(is_draft,false)=true
      AND coalesce(list_on_marketplace,false)=false
  )::int AS pure_draft_null,
  count(*) FILTER (
    WHERE coalesce(is_draft,false)=false
      AND coalesce(list_on_marketplace,false)=false
      AND coalesce(is_sold,false)=false
      AND sm.mode_state IS NOT NULL
  )::int AS unpublished_with_mode_null,
  count(*) FILTER (
    WHERE coalesce(is_draft,false)=false
      AND coalesce(list_on_marketplace,false)=false
      AND coalesce(is_sold,false)=false
      AND coalesce(available_for_live,false)=true
      AND sm.mode_state IS NULL
  )::int AS live_only_no_mode_null,
  count(*) FILTER (
    WHERE coalesce(is_draft,false)=false
      AND coalesce(list_on_marketplace,false)=false
      AND coalesce(is_sold,false)=false
      AND coalesce(available_for_live,false)=false
      AND sm.mode_state IS NULL
  )::int AS unpublished_no_mode_null,
  count(*) FILTER (WHERE state IS NULL)::int AS state_null_total
FROM public.products p
LEFT JOIN seller_mode sm ON sm.seller_id = p.seller_id
WHERE p.state IS NULL
"""

DIST_SQL = """
SELECT coalesce(state, '<NULL>') AS state, count(*)::int AS n
FROM public.products
GROUP BY 1
ORDER BY n DESC
"""

RESIDUAL_DETAIL_SQL = """
WITH seller_mode AS (
  SELECT seller_id, mode() WITHIN GROUP (ORDER BY state) AS mode_state
  FROM public.products
  WHERE state IS NOT NULL
  GROUP BY seller_id
)
SELECT
  CASE
    WHEN coalesce(p.is_draft,false)=true
         AND coalesce(p.list_on_marketplace,false)=false
      THEN 'pure_draft_form_allows_null'
    WHEN sm.mode_state IS NOT NULL
         AND (
           coalesce(p.list_on_marketplace,false)=true
           OR coalesce(p.is_sold,false)=true
           OR (
             coalesce(p.is_draft,false)=false
             AND coalesce(p.list_on_marketplace,false)=false
           )
         )
         AND NOT (
           (
             coalesce(p.is_draft,false)=true
             AND p.price IS NOT NULL AND p.price >= 0 AND p.price <= 100000
           )
           OR (
             coalesce(p.is_draft,false)=false
             AND p.price IS NOT NULL AND p.price >= 0.01 AND p.price <= 100000
             AND p.title IS NOT NULL AND length(trim(p.title)) >= 1 AND length(p.title) <= 120
           )
         )
      THEN 'owner_guard_price_title_blocked'
    WHEN coalesce(p.available_for_live,false)=true
         AND coalesce(p.list_on_marketplace,false)=false
         AND sm.mode_state IS NULL
      THEN 'live_only_no_seller_mode'
    WHEN coalesce(p.is_draft,false)=false
         AND coalesce(p.list_on_marketplace,false)=false
         AND coalesce(p.is_sold,false)=false
         AND sm.mode_state IS NULL
      THEN 'unpublished_c3_audit_no_seller_mode'
    WHEN coalesce(p.list_on_marketplace,false)=true
      THEN 'UNEXPECTED_listed_still_null'
    WHEN coalesce(p.is_sold,false)=true
      THEN 'UNEXPECTED_sold_still_null'
    ELSE 'other'
  END AS reason,
  count(*)::int AS n
FROM public.products p
LEFT JOIN seller_mode sm ON sm.seller_id = p.seller_id
WHERE p.state IS NULL
GROUP BY 1
ORDER BY n DESC
"""


def main() -> int:
    if not MIG.exists():
        raise SystemExit(f"migration missing: {MIG}")
    sql = MIG.read_text(encoding="utf-8")

    # BEFORE (read-only)
    conn_ro = cred_pg.connect(read_only=True)
    before = {
        "totals": cred_pg.q(conn_ro, BEFORE_SQL),
        "null_cohorts": cred_pg.q(conn_ro, COHORT_SQL),
        "state_dist": cred_pg.q(conn_ro, DIST_SQL),
    }
    conn_ro.close()

    proof_before = {
        "project": "bpmpkzwnrbmuqnhgdscf",
        "captured_at": datetime.now(timezone.utc).isoformat(),
        "phase": "before",
        **before,
    }
    (PROVAS / "A1_311_STATE_NULL_BEFORE.json").write_text(
        json.dumps(proof_before, indent=2, default=str, ensure_ascii=False),
        encoding="utf-8",
    )
    print("BEFORE", json.dumps(before["totals"], default=str))

    # APPLY (write) — strip outer BEGIN/COMMIT; drive transaction from client
    body = sql
    for token in ("begin;", "BEGIN;", "commit;", "COMMIT;"):
        body = body.replace(token, "")

    conn_w = cred_pg.connect(read_only=False)
    conn_w.autocommit = False
    cur = conn_w.cursor()
    cur.execute("SET default_transaction_read_only = off")
    try:
        cur.execute(body)
        conn_w.commit()
        applied_ok = True
        apply_err = None
    except Exception as e:
        conn_w.rollback()
        applied_ok = False
        apply_err = str(e)
        conn_w.close()
        raise SystemExit(f"APPLY_FAILED: {apply_err}")
    finally:
        cur.close()
        try:
            conn_w.close()
        except Exception:
            pass
    print("APPLIED", MIG.name, "ok=", applied_ok)

    # AFTER
    conn_ro2 = cred_pg.connect(read_only=True)
    after = {
        "totals": cred_pg.q(conn_ro2, BEFORE_SQL),
        "null_cohorts": cred_pg.q(conn_ro2, COHORT_SQL),
        "state_dist": cred_pg.q(conn_ro2, DIST_SQL),
        "residual_reasons": cred_pg.q(conn_ro2, RESIDUAL_DETAIL_SQL),
        "listed_still_null": cred_pg.q(
            conn_ro2,
            """
            SELECT count(*)::int AS n
            FROM public.products
            WHERE state IS NULL AND coalesce(list_on_marketplace,false)=true
            """,
        ),
        "sold_still_null": cred_pg.q(
            conn_ro2,
            """
            SELECT count(*)::int AS n
            FROM public.products
            WHERE state IS NULL AND coalesce(is_sold,false)=true
            """,
        ),
        "fn_canonicalize_exists": cred_pg.q(
            conn_ro2,
            """
            SELECT count(*)::int AS n
            FROM pg_proc p
            JOIN pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname='public' AND p.proname='batata_canonicalize_product_state'
            """,
        ),
    }
    conn_ro2.close()

    proof_after = {
        "project": "bpmpkzwnrbmuqnhgdscf",
        "captured_at": datetime.now(timezone.utc).isoformat(),
        "phase": "after",
        "migration": MIG.name,
        "policy": {
            "fill": [
                "list_on_marketplace=true via seller modal state",
                "is_sold=true via seller modal state",
                "unpublished non-draft with seller modal state",
            ],
            "keep_null_justified": [
                "pure drafts (is_draft AND NOT list_on_marketplace) — form allows",
                "live-only / unpublished C3 audit rows with no seller mode — no signal",
                "fill-cohort rows failing owner_guard price/title (no price mutate)",
            ],
            "never": "blind one-state force (no global Novo/Bom default)",
        },
        **after,
    }
    (PROVAS / "A1_311_STATE_NULL_AFTER.json").write_text(
        json.dumps(proof_after, indent=2, default=str, ensure_ascii=False),
        encoding="utf-8",
    )
    print("AFTER", json.dumps(after["totals"], default=str))
    print("RESIDUAL", json.dumps(after["residual_reasons"], default=str, ensure_ascii=False))
    print("LISTED_STILL_NULL", after["listed_still_null"])
    print("SOLD_STILL_NULL", after["sold_still_null"])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
