#!/usr/bin/env python3
"""Prove LM-00918: amount 0.01 rejected by trigger/CHECK on a real product."""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\underpay_blocked_321.json"
)


def main() -> int:
    conn, where = connect()
    out = {"where": where}
    with conn.cursor() as cur:
        cur.execute(
            """
            select id, seller_id, price
            from public.products
            where coalesce(price,0) >= 5
              and seller_id is not null
            order by created_at desc nulls last
            limit 1
            """
        )
        pid, seller, price = cur.fetchone()
        out["product"] = {"id": str(pid), "seller": str(seller), "price": float(price)}
        # pick a different buyer-looking uuid from profiles
        cur.execute(
            """
            select id from public.profiles
            where id is distinct from %s::uuid
            limit 1
            """,
            (str(seller),),
        )
        buyer = cur.fetchone()[0]
        out["buyer"] = str(buyer)

        # Bypass RLS as postgres; trigger still fires
        try:
            cur.execute(
                """
                insert into public.product_offers (
                  product_id, buyer_id, seller_id, offered_by, amount, status
                ) values (%s::uuid, %s::uuid, %s::uuid, 'buyer', 0.01, 'pending')
                returning id
                """,
                (str(pid), str(buyer), str(seller)),
            )
            new_id = cur.fetchone()[0]
            conn.rollback()
            out["result"] = {"unexpected_ok": str(new_id)}
        except Exception as e:
            conn.rollback()
            out["result"] = {"blocked": True, "err": str(e)[:300]}

        # Control: amount = 2 should pass trigger floor (may fail FK/auth later)
        try:
            cur.execute(
                """
                insert into public.product_offers (
                  product_id, buyer_id, seller_id, offered_by, amount, status
                ) values (%s::uuid, %s::uuid, %s::uuid, 'buyer', 2.00, 'pending')
                returning id
                """,
                (str(pid), str(buyer), str(seller)),
            )
            new_id = cur.fetchone()[0]
            # rollback so we don't leave junk
            conn.rollback()
            out["control_eur2"] = {"would_insert": str(new_id), "rolled_back": True}
        except Exception as e:
            conn.rollback()
            out["control_eur2"] = {"err": str(e)[:300]}
    conn.close()
    OUT.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(json.dumps(out, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
