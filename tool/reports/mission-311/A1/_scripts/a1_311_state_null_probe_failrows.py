#!/usr/bin/env python3
import json, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import cred_pg

conn = cred_pg.connect(read_only=True)
rows = cred_pg.q(
    conn,
    """
    WITH seller_mode AS (
      SELECT seller_id, mode() WITHIN GROUP (ORDER BY state) AS mode_state
      FROM public.products
      WHERE state IS NOT NULL
      GROUP BY seller_id
    ),
    targets AS (
      SELECT p.*, sm.mode_state
      FROM public.products p
      INNER JOIN seller_mode sm ON sm.seller_id = p.seller_id
      WHERE p.state IS NULL
        AND sm.mode_state IS NOT NULL
        AND (
          coalesce(p.list_on_marketplace, false) = true
          OR coalesce(p.is_sold, false) = true
          OR (
            coalesce(p.is_draft, false) = false
            AND coalesce(p.list_on_marketplace, false) = false
          )
        )
    )
    SELECT id, left(coalesce(title,''),40) AS title, price, is_draft, is_sold,
           list_on_marketplace, mode_state,
           CASE
             WHEN coalesce(is_draft,false)=false
                  AND (price IS NULL OR price < 0.01 OR price > 100000)
               THEN 'fail_price_non_draft'
             WHEN coalesce(is_draft,false)=true
                  AND (price IS NULL OR price < 0 OR price > 100000)
               THEN 'fail_price_draft'
             WHEN coalesce(is_draft,false)=false
                  AND (title IS NULL OR length(trim(title)) < 1 OR length(title) > 120)
               THEN 'fail_title_non_draft'
             ELSE 'ok'
           END AS guard_status
    FROM targets
    WHERE NOT (
      -- ok path
      (coalesce(is_draft,false)=true AND price IS NOT NULL AND price >= 0 AND price <= 100000)
      OR (coalesce(is_draft,false)=false AND price IS NOT NULL AND price >= 0.01 AND price <= 100000
          AND title IS NOT NULL AND length(trim(title)) >= 1 AND length(title) <= 120)
    )
    OR true
    """,
)
# simplify: just classify all targets
rows = cred_pg.q(
    conn,
    """
    WITH seller_mode AS (
      SELECT seller_id, mode() WITHIN GROUP (ORDER BY state) AS mode_state
      FROM public.products
      WHERE state IS NOT NULL
      GROUP BY seller_id
    ),
    targets AS (
      SELECT p.*, sm.mode_state
      FROM public.products p
      INNER JOIN seller_mode sm ON sm.seller_id = p.seller_id
      WHERE p.state IS NULL
        AND sm.mode_state IS NOT NULL
        AND (
          coalesce(p.list_on_marketplace, false) = true
          OR coalesce(p.is_sold, false) = true
          OR (
            coalesce(p.is_draft, false) = false
            AND coalesce(p.list_on_marketplace, false) = false
          )
        )
    )
    SELECT
      CASE
        WHEN coalesce(is_draft,false)=false
             AND (price IS NULL OR price < 0.01 OR price > 100000)
          THEN 'fail_price_non_draft'
        WHEN coalesce(is_draft,false)=true
             AND (price IS NULL OR price < 0 OR price > 100000)
          THEN 'fail_price_draft'
        WHEN coalesce(is_draft,false)=false
             AND (title IS NULL OR length(trim(title)) < 1 OR length(title) > 120)
          THEN 'fail_title_non_draft'
        ELSE 'ok_for_guard'
      END AS guard_status,
      count(*)::int AS n
    FROM targets
    GROUP BY 1
    ORDER BY n DESC
    """,
)
print(json.dumps(rows, indent=2, default=str))
detail = cred_pg.q(
    conn,
    """
    WITH seller_mode AS (
      SELECT seller_id, mode() WITHIN GROUP (ORDER BY state) AS mode_state
      FROM public.products WHERE state IS NOT NULL GROUP BY seller_id
    )
    SELECT p.id, left(coalesce(p.title,''),40) title, p.price, p.is_draft,
           p.is_sold, p.list_on_marketplace, sm.mode_state
    FROM public.products p
    INNER JOIN seller_mode sm ON sm.seller_id=p.seller_id
    WHERE p.state IS NULL AND sm.mode_state IS NOT NULL
      AND (
        coalesce(p.list_on_marketplace,false)=true
        OR coalesce(p.is_sold,false)=true
        OR (coalesce(p.is_draft,false)=false AND coalesce(p.list_on_marketplace,false)=false)
      )
      AND coalesce(p.is_draft,false)=false
      AND (p.price IS NULL OR p.price < 0.01 OR p.price > 100000
           OR p.title IS NULL OR length(trim(p.title)) < 1 OR length(p.title) > 120)
    """,
)
print("DETAIL", json.dumps(detail, indent=2, default=str, ensure_ascii=False))
conn.close()
