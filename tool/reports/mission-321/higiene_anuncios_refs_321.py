#!/usr/bin/env python3
"""PROD: diagnose + hygiene products with is_draft AND list_on_marketplace."""
from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect  # noqa: E402

OUT = Path(__file__).resolve().parent / "provas" / "higiene_anuncios_refs_321.json"


def main() -> int:
    conn, where = connect()
    out: dict = {"where": where, "apply": False}
    try:
        with conn.cursor() as cur:
            cur.execute(
                """
                select p.id, p.ref_code, p.title, p.is_draft, p.list_on_marketplace,
                       p.is_sold, p.state, p.seller_id, u.email, p.created_at
                from products p
                left join auth.users u on u.id = p.seller_id
                where p.is_draft is true
                  and coalesce(p.list_on_marketplace, false) is true
                order by p.created_at desc nulls last
                limit 50
                """
            )
            cols = [d[0] for d in cur.description]
            rows = [dict(zip(cols, r)) for r in cur.fetchall()]
            out["draft_listed_before"] = rows
            out["draft_listed_count_before"] = len(rows)

            cur.execute(
                """
                select p.id, p.ref_code, p.title, p.is_draft, p.list_on_marketplace,
                       p.is_sold, p.state, u.email
                from products p
                left join auth.users u on u.id = p.seller_id
                where p.ref_code in ('1','2','3')
                order by u.email nulls last, p.ref_code
                limit 40
                """
            )
            cols = [d[0] for d in cur.description]
            out["ref_code_123"] = [dict(zip(cols, r)) for r in cur.fetchall()]

            # Structural hygiene: draft must not be listed on marketplace.
            # Prefer unlisting (keep draft) over publishing incomplete drafts.
            apply = "--apply" in sys.argv
            out["apply"] = apply
            if apply and rows:
                ids = [r["id"] for r in rows]
                cur.execute(
                    """
                    update products
                    set list_on_marketplace = false
                    where id = any(%s::uuid[])
                      and is_draft is true
                      and coalesce(list_on_marketplace, false) is true
                    returning id, ref_code, title, seller_id
                    """,
                    (ids,),
                )
                fixed = [dict(zip([d[0] for d in cur.description], r)) for r in cur.fetchall()]
                conn.commit()
                out["fixed"] = fixed
            elif apply:
                out["fixed"] = []

            cur.execute(
                """
                select count(*) from products
                where is_draft is true
                  and coalesce(list_on_marketplace, false) is true
                """
            )
            out["draft_listed_count_after"] = cur.fetchone()[0]
    finally:
        conn.close()

    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(out, default=str, indent=2, ensure_ascii=False), encoding="utf-8")
    print(json.dumps(out, default=str, indent=2, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
