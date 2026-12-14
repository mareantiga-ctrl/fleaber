#!/usr/bin/env python3
"""
LM-00918 / LM-00913: expire residual underpay rows, then CHECK amount >= 1.
LM-01324: note orphan pago (no money mutate).
LM-01294: GC processed expire_queue >30d.
"""
from __future__ import annotations

import json
import sys
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\underpay_check_orphan_321.json"
)


def main() -> int:
    conn, where = connect()
    out = {"where": where, "ts": datetime.now(timezone.utc).isoformat(), "steps": []}
    with conn.cursor() as cur:
        cur.execute(
            """
            select pg_get_functiondef('public.batata_product_offers_guard_authority()'::regprocedure)
            """
        )
        body = cur.fetchone()[0]
        out["guard_has_underpay"] = "invalid_offer_amount" in body and "0.40" in body

        cur.execute(
            """
            select id, amount, status, created_at
            from public.product_offers
            where amount < 1
            order by created_at desc
            limit 50
            """
        )
        under = [
            {
                "id": str(r[0]),
                "amount": float(r[1]),
                "status": r[2],
                "created": str(r[3]),
            }
            for r in cur.fetchall()
        ]
        out["underpay_rows_before"] = under

        # Expire non-terminal underpay residues; bump terminal ones to amount=1 only if needed for CHECK?
        # Prefer expire pending; for accepted historical underpay — Owner money risk: leave and use NOT VALID.
        cur.execute(
            """
            update public.product_offers
               set status = 'expired',
                   responded_at = coalesce(responded_at, timezone('utc', now()))
             where amount < 1
               and status in ('pending')
            """
        )
        out["steps"].append(f"expired_pending_underpay={cur.rowcount}")

        cur.execute("select count(*)::int from public.product_offers where amount < 1")
        remain = cur.fetchone()[0]
        out["underpay_remain_any_status"] = remain

        if remain == 0:
            cur.execute(
                """
                alter table public.product_offers
                  drop constraint if exists product_offers_amount_check;
                alter table public.product_offers
                  add constraint product_offers_amount_check
                  check (amount >= 1::numeric and amount <= 100000::numeric);
                """
            )
            out["steps"].append("CHECK amount>=1 VALID")
        else:
            # NOT VALID so new inserts enforce; old residues documented
            cur.execute(
                """
                alter table public.product_offers
                  drop constraint if exists product_offers_amount_check;
                alter table public.product_offers
                  add constraint product_offers_amount_check
                  check (amount >= 1::numeric and amount <= 100000::numeric) not valid;
                """
            )
            out["steps"].append("CHECK amount>=1 NOT VALID (legacy underpay rows remain)")

        cur.execute(
            """
            select conname, pg_get_constraintdef(oid), convalidated
            from pg_constraint
            where conrelid='public.product_offers'::regclass
              and conname='product_offers_amount_check'
            """
        )
        r = cur.fetchone()
        out["new_check"] = {
            "name": r[0],
            "def": r[1],
            "validated": r[2],
        }

        orphan_id = "710f89da-844f-47d9-a292-61da61c47165"
        cur.execute(
            """
            select id, status, payment_method, stripe_payment_intent_id,
                   stripe_checkout_session_id, created_at
            from public.orders where id = %s::uuid
            """,
            (orphan_id,),
        )
        row = cur.fetchone()
        out["orphan"] = {
            "id": str(row[0]),
            "status": row[1],
            "pm": row[2],
            "pi": row[3],
            "cs": row[4],
            "created": str(row[5]),
            "owner_assist": "finance heal / no C1 money mutate",
        }

        # stripe_checkout_events schema
        cur.execute(
            """
            select column_name from information_schema.columns
            where table_schema='public' and table_name='stripe_checkout_events'
            order by ordinal_position
            """
        )
        ev_cols = [r[0] for r in cur.fetchall()]
        out["stripe_checkout_events_cols"] = ev_cols
        if "event" in ev_cols and "payload" in ev_cols:
            cur.execute(
                """
                insert into public.stripe_checkout_events (event, payload, created_at)
                values (
                  'ops_orphan_pago_no_stripe_ids_noted_321',
                  jsonb_build_object('order_id', %s::text, 'lm', 'LM-01324'),
                  timezone('utc', now())
                )
                """,
                (orphan_id,),
            )
            out["steps"].append("noted orphan event")
        else:
            out["steps"].append("skip orphan event — schema mismatch")

        cur.execute(
            """
            delete from public.commerce_checkout_expire_queue q
            using public.commerce_checkout_attempts a
            where q.attempt_id = a.id
              and q.processed_at is not null
              and q.processed_at < now() - interval '30 days'
              and a.status::text in (
                'timed_out','payment_abandoned','expired','payment_succeeded'
              )
            """
        )
        out["steps"].append(f"gc_expire_queue_30d={cur.rowcount}")

        conn.commit()
    conn.close()
    OUT.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
    print(json.dumps(out, indent=2, default=str)[:5000])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
