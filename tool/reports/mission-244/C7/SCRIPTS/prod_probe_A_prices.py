"""243-C7 Subagente A — preços, descontos, conjuntos, proteção (cego)."""
from __future__ import annotations

import json
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(__file__).resolve().parents[1] / "PROVAS" / "A"


def js_round(x: float) -> int:
    return int(math.floor(x + 0.5)) if x >= 0 else int(math.ceil(x - 0.5))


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
    out: dict = {"domain": "A", "host": where}

    # Fee formula indep
    cases = []
    for items, ship in [
        (1000, 299),
        (710, 0),
        (30, 0),
        (500, 449),
        (2599, 0),
        (1, 0),
        (9999, 899),
    ]:
        cur.execute(
            "select public.batata_commerce_protection_fee_cents(%s,%s)", (items, ship)
        )
        sql = cur.fetchone()[0]
        indep = js_round(65 + 0.05 * (items + ship))
        cases.append(
            {
                "items": items,
                "ship": ship,
                "sql": sql,
                "indep": indep,
                "match": sql == indep,
            }
        )
    out["protection_fee"] = cases

    fee_fn = fndef(cur, "batata_commerce_protection_fee_cents")
    out["fee_fn_snip"] = fee_fn[:400]
    Path(OUT / "def_protection_fee.sql").write_text(fee_fn or "", encoding="utf-8")

    # Bundle mark / quote / discount paths
    for name in (
        "batata_bundle_mark_purchased",
        "batata_commerce_revalidate_lines",
        "batata_bundle_quote_before_pay",
        "batata_commerce_checkout_begin",
    ):
        body = fndef(cur, name)
        out[f"fn_{name}"] = {
            "exists": bool(body),
            "len": len(body),
            "grants": grants(cur, name) if body else [],
            "mentions_client_price": "line_total" in (body or "").lower()
            or "unit_price" in (body or "").lower(),
            "uses_catalog_price": "products" in (body or "") and "price" in (body or ""),
        }

    # Recent paid: contract vs paid vs indep (single + bag)
    cur.execute(
        """
        select
          left(o.id::text,8),
          o.amount_paid_cents,
          o.contract_unit_cents,
          coalesce(o.contract_qty, o.quantity, 1),
          coalesce(o.shipping_cents_charged, 0),
          o.checkout_attempt_id::text,
          o.payment_method,
          o.status,
          o.bundle_id is not null
        from public.orders o
        where coalesce(o.amount_paid_cents,0) > 0
        order by o.created_at desc nulls last
        limit 25
        """
    )
    lines = []
    for r in cur.fetchall():
        items = int(r[2] * r[3]) if r[2] is not None else None
        ship = int(r[4] or 0)
        paid = int(r[1])
        prot = indep = None
        if items is not None:
            cur.execute(
                "select public.batata_commerce_protection_fee_cents(%s,%s)",
                (items, ship),
            )
            prot = cur.fetchone()[0]
            indep = items + ship + prot
        lines.append(
            {
                "oid": r[0],
                "paid": paid,
                "items": items,
                "ship": ship,
                "prot": prot,
                "indep": indep,
                "match": paid == indep if indep is not None else None,
                "aid": (r[5] or "")[:8],
                "method": r[6],
                "status": r[7],
                "bundle": r[8],
            }
        )
    out["paid_recon_lines"] = lines

    cur.execute(
        """
        select
          left(a.id::text,8),
          a.items_cents, a.shipping_cents, a.protection_fee_cents, a.total_cents,
          sum(o.amount_paid_cents)::int, count(*)::int
        from public.commerce_checkout_attempts a
        join public.orders o on o.checkout_attempt_id = a.id
        where coalesce(o.amount_paid_cents,0) > 0
        group by a.id, a.items_cents, a.shipping_cents, a.protection_fee_cents, a.total_cents
        having count(*) >= 1
        order by max(o.created_at) desc nulls last
        limit 12
        """
    )
    out["attempt_recon"] = [
        {
            "aid": r[0],
            "items": r[1],
            "ship": r[2],
            "prot": r[3],
            "total": r[4],
            "sum_paid": r[5],
            "n": r[6],
            "sum_eq_total": r[5] == r[4],
            "arith_ok": (r[1] or 0) + (r[2] or 0) + (r[3] or 0) == r[4],
        }
        for r in cur.fetchall()
    ]

    # Money guard — client cannot change price cols
    money = fndef(cur, "batata_orders_guard_money_cols")
    out["money_guard"] = {
        "price_total": "price_total" in money,
        "contract_unit": "contract_unit_cents" in money,
        "amount_paid": "amount_paid_cents" in money,
        "shipping_charged": "shipping_cents_charged" in money,
        "funds_hold": "funds_hold_until" in money,
    }

    path = OUT / "probe_A.json"
    path.write_text(json.dumps(out, indent=2, ensure_ascii=False, default=str), encoding="utf-8")
    print(json.dumps({k: out[k] for k in out if k != "paid_recon_lines"}, indent=2, default=str)[:8000])
    print("paid_mismatch", sum(1 for x in lines if x.get("match") is False))
    conn.close()


if __name__ == "__main__":
    main()
