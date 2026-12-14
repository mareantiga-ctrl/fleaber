#!/usr/bin/env python3
"""LM-01556 — payment_succeeded attempts with holds consumed / order missing."""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\orphan_payment_succeeded_321.json"
)


def main() -> int:
    conn, where = connect()
    out = {"where": where}
    with conn.cursor() as cur:
        cur.execute(
            """
            select a.id, a.status, a.created_at, a.buyer_id, a.seller_id,
                   a.stripe_checkout_session_id, a.stripe_payment_intent_id,
                   a.total_cents,
                   (select count(*) from public.commerce_checkout_holds h
                      where h.attempt_id=a.id and h.consumed_at is not null) as holds_consumed,
                   (select count(*) from public.commerce_checkout_holds h
                      where h.attempt_id=a.id and h.released_at is null and h.consumed_at is null) as holds_open,
                   (select count(*) from public.orders o
                      where o.stripe_checkout_session_id = a.stripe_checkout_session_id
                         or o.stripe_payment_intent_id = a.stripe_payment_intent_id) as orders_by_stripe
            from public.commerce_checkout_attempts a
            where a.status = 'payment_succeeded'
              and a.created_at > now() - interval '90 days'
            order by a.created_at desc
            limit 50
            """
        )
        names = [d[0] for d in cur.description]
        rows = [
            {names[i]: (str(r[i]) if r[i] is not None else None) for i in range(len(names))}
            for r in cur.fetchall()
        ]
        orphans = [
            r
            for r in rows
            if int(r.get("orders_by_stripe") or 0) == 0
        ]
        out["n_payment_succeeded_sample"] = len(rows)
        out["n_orphan_no_order"] = len(orphans)
        out["orphans"] = orphans[:20]
        out["sample"] = rows[:10]

        # Also: payment_succeeded with holds still open
        stuck_holds = [
            r for r in rows if int(r.get("holds_open") or 0) > 0
        ]
        out["n_with_open_holds"] = len(stuck_holds)
        out["open_holds"] = stuck_holds[:10]
    conn.close()
    OUT.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(json.dumps(out, indent=2)[:5000])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
