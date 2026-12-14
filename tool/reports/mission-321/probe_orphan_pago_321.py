#!/usr/bin/env python3
"""Investigate LM-01324 orphan pago stripe without pi_/cs_."""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\orphan_pago_stripe_321.json"
)


def main() -> int:
    conn, where = connect()
    out = {"where": where}
    with conn.cursor() as cur:
        cur.execute(
            """
            select column_name from information_schema.columns
            where table_schema='public' and table_name='orders'
              and (
                column_name ilike '%stripe%'
                or column_name ilike '%payment%'
                or column_name in ('status','amount_paid','total','created_at','id','buyer_id','seller_id')
              )
            order by ordinal_position
            """
        )
        out["order_cols"] = [r[0] for r in cur.fetchall()]

        # build dynamic select of available stripe cols
        cols = set(out["order_cols"])
        select_bits = ["id", "status", "created_at"]
        for c in (
            "payment_method",
            "amount_paid",
            "total_amount",
            "stripe_payment_intent_id",
            "stripe_checkout_session_id",
            "stripe_charge_id",
            "provider_payment_id",
            "payment_intent_id",
            "checkout_session_id",
            "buyer_id",
            "seller_id",
            "notes",
            "source",
        ):
            if c in cols:
                select_bits.append(c)

        pi = "stripe_payment_intent_id" if "stripe_payment_intent_id" in cols else None
        cs = "stripe_checkout_session_id" if "stripe_checkout_session_id" in cols else None
        pm = "payment_method" if "payment_method" in cols else None

        where_sql = "status::text ilike '%pago%' and created_at > now() - interval '90 days'"
        if pm:
            where_sql += f" and coalesce({pm},'') ilike '%stripe%'"
        if pi:
            where_sql += f" and coalesce({pi},'') not like 'pi_%'"
        if cs:
            where_sql += f" and coalesce({cs},'') not like 'cs_%'"

        cur.execute(
            f"select {', '.join(select_bits)} from public.orders where {where_sql} order by created_at desc limit 20"
        )
        names = [d[0] for d in cur.description]
        rows = []
        for r in cur.fetchall():
            rows.append({names[i]: (str(r[i]) if r[i] is not None else None) for i in range(len(names))})
        out["orphans"] = rows

        # product_offers underpay gates
        cur.execute(
            """
            select pg_get_constraintdef(oid), conname
            from pg_constraint
            where conrelid = 'public.product_offers'::regclass
            order by conname
            """
        )
        out["product_offers_constraints"] = [
            {"name": r[1], "def": r[0]} for r in cur.fetchall()
        ]
        cur.execute(
            """
            select polname, polcmd, pg_get_expr(polqual, polrelid), pg_get_expr(polwithcheck, polrelid)
            from pg_policy
            where polrelid = 'public.product_offers'::regclass
            order by 1
            """
        )
        out["product_offers_policies"] = [
            {"name": r[0], "cmd": r[1], "using": r[2], "check": r[3]}
            for r in cur.fetchall()
        ]
        cur.execute(
            """
            select tgname, pg_get_triggerdef(oid)
            from pg_trigger
            where tgrelid = 'public.product_offers'::regclass and not tgisinternal
            order by 1
            """
        )
        out["product_offers_triggers"] = [
            {"name": r[0], "def": r[1][:300]} for r in cur.fetchall()
        ]

    conn.close()
    OUT.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
    print(json.dumps(out, indent=2, default=str)[:5000])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
