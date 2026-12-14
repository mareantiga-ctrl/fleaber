#!/usr/bin/env python3
"""LM-01424 — unlist TESTE-M266 / QA hygiene SKUs from marketplace (PROD)."""
from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect  # noqa: E402


def main() -> int:
    dry = "--dry-run" in sys.argv
    conn, where = connect()
    out: dict = {"where": where, "dry": dry}
    try:
        with conn.cursor() as cur:
            cur.execute(
                """
                select id, title, ref_code, list_on_marketplace
                from public.products
                where list_on_marketplace is true
                  and (
                    title ilike 'TESTE-%'
                    or title ilike '%TESTE-M266%'
                    or coalesce(ref_code,'') ilike 'TESTE-%'
                  )
                order by created_at desc
                limit 100
                """
            )
            rows = cur.fetchall()
            out["matched"] = [
                {"id": r[0], "title": r[1], "ref": r[2], "listed": r[3]} for r in rows
            ]
            out["matched_count"] = len(rows)
            if not dry and rows:
                ids = [r[0] for r in rows]
                cur.execute(
                    """
                    update public.products
                    set list_on_marketplace = false
                    where id = any(%s::uuid[])
                      and list_on_marketplace is true
                    """,
                    (ids,),
                )
                out["unlisted"] = cur.rowcount
            cur.execute(
                """
                select count(*) from public.products
                where list_on_marketplace is true
                  and (
                    title ilike 'TESTE-%'
                    or title ilike '%TESTE-M266%'
                    or coalesce(ref_code,'') ilike 'TESTE-%'
                  )
                """
            )
            out["still_listed"] = cur.fetchone()[0]
    finally:
        conn.close()

    dest = ROOT / "tool/reports/mission-321/provas/teste_sku_unlist_321.json"
    dest.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
    print(json.dumps(out, indent=2, default=str))
    return 0 if out.get("still_listed", 1) == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
