"""A3 RO: compare buyer order counts / recent titles for QA buyer (masked)."""
from __future__ import annotations

import importlib.util
import json
import os
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = ROOT / "tool" / "reports" / "mission-247" / "provas" / "a3"
OUT.mkdir(parents=True, exist_ok=True)

_spec = importlib.util.spec_from_file_location(
    "pg_credman", ROOT / "tool" / "reports" / "204-fecho" / "pg_credman.py"
)
assert _spec and _spec.loader
_pg = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_pg)


def main() -> int:
    env = (ROOT / "tool" / "live_ops_production.env").read_text(encoding="utf-8")
    buyer = ""
    for ln in env.splitlines():
        if ln.startswith("PROD_TEST_BUYER_H1132_ID="):
            buyer = ln.split("=", 1)[1].strip()
    conn, where = _pg.connect()
    cur = conn.cursor()
    cur.execute(
        """
        select count(*) filter (where buyer_id = %s::uuid) as as_buyer,
               count(*) filter (where seller_id = %s::uuid) as as_seller
        from public.orders
        """,
        (buyer, buyer),
    )
    counts = dict(zip([d[0] for d in cur.description], cur.fetchone()))
    cur.execute(
        """
        select id::text, status, amount_paid_cents, created_at::text,
               left(coalesce(payment_method,''), 24) as method
        from public.orders
        where buyer_id = %s::uuid
        order by created_at desc
        limit 12
        """,
        (buyer,),
    )
    cols = [d[0] for d in cur.description]
    rows = [dict(zip(cols, r)) for r in cur.fetchall()]
    for r in rows:
        r["id"] = (r["id"] or "")[:8] + "…"

    # Sellable product count (post-94600 expectation — currently PROD may still be old)
    cur.execute(
        """
        select pg_get_functiondef(p.oid) as def
        from pg_proc p
        join pg_namespace n on n.oid = p.pronamespace
        where n.nspname='public' and p.proname='batata_product_held_qty'
        limit 1
        """
    )
    held_def = cur.fetchone()
    held_has_released = False
    if held_def and held_def[0]:
        held_has_released = "released_at is null" in held_def[0].lower() or "released_at IS NULL" in held_def[0]

    report = {
        "at": datetime.now(timezone.utc).isoformat(),
        "db": where,
        "buyer_masked": buyer[:8] + "…",
        "counts": counts,
        "recent_as_buyer": rows,
        "held_qty_includes_released_at_null": held_has_released,
        "note": (
            "Hub and Android share OrdersTable buyer_id filter. "
            "F245-04 likely Vendido-default tab (F245-13) not missing RLS rows. "
            "ZIP247 defaults Encomendas to Comprado."
        ),
    }
    out = OUT / "orders_hub_android_ro.json"
    out.write_text(json.dumps(report, indent=2, ensure_ascii=False, default=str), encoding="utf-8")
    print(json.dumps(report, indent=2, ensure_ascii=False, default=str))
    cur.close()
    conn.close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
