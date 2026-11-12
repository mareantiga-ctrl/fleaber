#!/usr/bin/env python3
"""Cleanup leftover TESTE-C3-243-B orders/products (not baseline)."""
from __future__ import annotations

import importlib.util
import json
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = Path(__file__).resolve().parent / "PROVAS"
TAG = "TESTE-C3-243-B"

spec = importlib.util.spec_from_file_location(
    "z1442", ROOT / "tool/run_zip144_2_stripe_e2e_prod.py"
)
z = importlib.util.module_from_spec(spec)
assert spec.loader is not None
spec.loader.exec_module(z)


def main() -> None:
    z.load_env()
    conn, Cur = z.pg()
    cur = conn.cursor(cursor_factory=Cur)
    z.as_postgres(cur)
    cur.execute(
        """
        select o.id::text, o.status, o.delivery_point_ref,
               left(coalesce(p.title,''), 80) as title
        from public.orders o
        left join public.products p on p.id = o.product_id
        where o.delivery_point_ref like %s
           or coalesce(p.title, '') like %s
           or o.id in (
             '7e308b1d-654f-4461-ac7d-1ea04c629a98'::uuid,
             '1584f744-ce6c-40e6-9fc3-0de6bb3c9cad'::uuid
           )
        order by o.created_at desc nulls last
        limit 40
        """,
        (f"PUDO-{TAG}%", f"{TAG}%"),
    )
    rows = [dict(r) for r in cur.fetchall()]
    deleted_orders = 0
    if rows:
        ids = [r["id"] for r in rows]
        cur.execute("delete from public.orders where id = any(%s::uuid[])", (ids,))
        deleted_orders = len(ids)

    cur.execute(
        "select id::text, title from public.products where title like %s limit 40",
        (f"{TAG}%",),
    )
    prods = [dict(r) for r in cur.fetchall()]
    deleted_products = 0
    if prods:
        pids = [p["id"] for p in prods]
        cur.execute(
            "update public.chats set product_id=null where product_id = any(%s::uuid[])",
            (pids,),
        )
        cur.execute(
            "delete from public.orders where product_id = any(%s::uuid[])",
            (pids,),
        )
        cur.execute(
            "delete from public.products where id = any(%s::uuid[])",
            (pids,),
        )
        deleted_products = len(pids)

    out = {
        "found_orders": rows,
        "deleted_orders": deleted_orders,
        "found_products": prods,
        "deleted_products": deleted_products,
    }
    (OUT / "B04b_cleanup.json").write_text(
        json.dumps(out, indent=2, ensure_ascii=False, default=str), encoding="utf-8"
    )
    print(json.dumps(out, indent=2, default=str)[:2000])
    cur.close()
    conn.close()


if __name__ == "__main__":
    main()
