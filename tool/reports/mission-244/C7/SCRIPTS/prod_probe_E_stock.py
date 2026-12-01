"""243-C7 Subagente E — reservas, concorrência, expiração, stock (cego)."""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(__file__).resolve().parents[1] / "PROVAS" / "E"


def fndef(cur, name: str) -> str:
    cur.execute(
        """
        select pg_get_functiondef(p.oid)
        from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and p.proname=%s
        order by p.oid desc limit 1
        """,
        (name,),
    )
    row = cur.fetchone()
    return row[0] if row else ""


def grants(cur, name: str):
    cur.execute(
        """
        select grantee from information_schema.routine_privileges
        where routine_schema='public' and routine_name=%s and privilege_type='EXECUTE'
        """,
        (name,),
    )
    return sorted({r[0] for r in cur.fetchall()})


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    conn, where = connect()
    cur = conn.cursor()
    out: dict = {"domain": "E", "host": where}

    for name in (
        "batata_product_checkout_available",
        "batata_product_held_qty",
        "batata_reserve_with_policy",
        "batata_orders_guard_lrr_capacity",
        "batata_expire_stale_commerce_checkouts",
    ):
        body = fndef(cur, name)
        if body:
            Path(OUT / f"def_{name}.sql").write_text(body, encoding="utf-8")
            out[f"fn_{name}"] = {
                "grants": grants(cur, name),
                "len": len(body),
                "for_update": "for update" in body.lower(),
                "expires": "expires_at" in body,
            }

    # Holds status
    cur.execute(
        """
        select coalesce(status,'null'), count(*),
               count(*) filter (where expires_at < now()) as expired,
               count(*) filter (where released_at is null and consumed_at is null) as openish
        from public.commerce_checkout_holds
        group by 1 order by 2 desc
        """
    )
    out["holds"] = [
        {"status": r[0], "n": r[1], "expired": r[2], "openish": r[3]}
        for r in cur.fetchall()
    ]

    # Sample available vs expired active holds
    cur.execute(
        """
        select h.product_id::text, p.quantity, sum(h.quantity)::int
        from public.commerce_checkout_holds h
        join public.products p on p.id = h.product_id
        where h.status = 'active' and h.expires_at < now()
        group by 1, 2
        order by 3 desc
        limit 5
        """
    )
    samples = []
    for r in cur.fetchall():
        cur.execute(
            "select public.batata_product_checkout_available(%s::uuid, null, 1)",
            (r[0],),
        )
        samples.append(
            {
                "product": r[0][:8],
                "stock": r[1],
                "expired_active_qty": r[2],
                "available_rpc": cur.fetchone()[0],
            }
        )
    out["expired_active_vs_avail"] = samples

    # Vacation + reserve
    res = fndef(cur, "batata_reserve_with_policy")
    out["reserve_vacation"] = "vacation" in (res or "").lower()

    # Concurrent LRR
    lrr = fndef(cur, "batata_orders_guard_lrr_capacity")
    out["lrr"] = {
        "exists": bool(lrr),
        "for_update": "for update" in (lrr or "").lower(),
        "snip": (lrr or "")[:500],
    }

    # Bundle purchased race grants
    out["bundle_mark_grants"] = grants(cur, "batata_bundle_mark_purchased")

    # Guest sessions
    out["guest_create_grants"] = grants(cur, "batata_commerce_guest_session_create")

    path = OUT / "probe_E.json"
    path.write_text(json.dumps(out, indent=2, ensure_ascii=False, default=str), encoding="utf-8")
    print(json.dumps(out, indent=2, ensure_ascii=False, default=str)[:10000])
    conn.close()


if __name__ == "__main__":
    main()
