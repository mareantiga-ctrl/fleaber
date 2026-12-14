#!/usr/bin/env python3
"""Probe commerce_checkout_* zombies for LM-01206/01214/01294."""
from __future__ import annotations

import json
import sys
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\commerce_zombies_321.json"
)


def main() -> int:
    conn, where = connect()
    out = {"where": where, "ts": datetime.now(timezone.utc).isoformat()}
    with conn.cursor() as cur:
        cur.execute(
            """
            select column_name from information_schema.columns
            where table_schema='public' and table_name='commerce_checkout_attempts'
            order by ordinal_position
            """
        )
        out["attempt_cols"] = [r[0] for r in cur.fetchall()]

        cur.execute(
            """
            select status, count(*)::int
            from public.commerce_checkout_attempts
            where created_at > now() - interval '30 days'
            group by 1 order by 2 desc
            """
        )
        out["attempts_30d"] = {str(r[0]): r[1] for r in cur.fetchall()}

        cur.execute(
            """
            select count(*)::int
            from public.commerce_checkout_attempts
            where status::text in ('pending','payment_processing','open','created','awaiting_payment')
              and created_at < now() - interval '2 hours'
            """
        )
        out["stale_open_gt_2h"] = cur.fetchone()[0]

        # stripe id columns — discover
        stripe_cols = [
            c
            for c in out["attempt_cols"]
            if "stripe" in c.lower() or c.endswith("_id") and ("cs" in c or "pi" in c or "session" in c)
        ]
        out["stripe_like_cols"] = stripe_cols

        # holds
        cur.execute(
            """
            select column_name from information_schema.columns
            where table_schema='public' and table_name='commerce_checkout_holds'
            order by ordinal_position
            """
        )
        out["hold_cols"] = [r[0] for r in cur.fetchall()]

        # expire queue cols first (needed below)
        cur.execute(
            """
            select column_name from information_schema.columns
            where table_schema='public' and table_name='commerce_checkout_expire_queue'
            order by ordinal_position
            """
        )
        out["queue_cols"] = [r[0] for r in cur.fetchall()]

        hold_fk = "attempt_id" if "attempt_id" in out["hold_cols"] else "checkout_attempt_id"
        released_expr = "h.released_at"
        if "released_at" not in out["hold_cols"]:
            released_expr = "null"
        consumed_expr = "h.consumed_at" if "consumed_at" in out["hold_cols"] else "null"
        cur.execute(
            f"""
            select count(*)::int
            from public.commerce_checkout_holds h
            join public.commerce_checkout_attempts a on a.id = h.{hold_fk}
            where coalesce({released_expr}, {consumed_expr}) is null
              and a.status::text in (
                'timed_out','payment_abandoned','expired','cancelled','canceled','failed'
              )
            """
        )
        out["holds_unreleased_on_dead_attempt"] = cur.fetchone()[0]
        out["hold_fk"] = hold_fk

        ts_col = next(
            (
                c
                for c in ("created_at", "enqueued_at", "next_retry_at", "updated_at")
                if c in out["queue_cols"]
            ),
            None,
        )
        if ts_col:
            cur.execute(
                f"""
                select count(*)::int,
                       count(*) filter (where {ts_col} < now() - interval '1 day')::int
                from public.commerce_checkout_expire_queue
                """
            )
            r = cur.fetchone()
            out["queue_total"] = r[0]
            out["queue_older_1d"] = r[1]
            out["queue_ts_col"] = ts_col
        else:
            cur.execute("select count(*)::int from public.commerce_checkout_expire_queue")
            out["queue_total"] = cur.fetchone()[0]
            out["queue_older_1d"] = None

        # sample queue
        order_col = ts_col or "attempt_id"
        cur.execute(
            f"""
            select q.attempt_id, q.{order_col}, a.status,
                   a.stripe_checkout_session_id, a.stripe_payment_intent_id,
                   q.processed_at, q.reason
            from public.commerce_checkout_expire_queue q
            left join public.commerce_checkout_attempts a on a.id = q.attempt_id
            order by q.{order_col} desc nulls last
            limit 15
            """
        )
        out["queue_sample"] = [
            {
                "attempt_id": str(r[0]),
                "ts": str(r[1]),
                "astatus": r[2],
                "cs": r[3],
                "pi": r[4],
                "processed_at": str(r[5]) if r[5] is not None else None,
                "reason": r[6],
            }
            for r in cur.fetchall()
        ]

        # unprocessed queue where attempt already timed_out and no stripe ids (LM-01294)
        cur.execute(
            """
            select count(*)::int
            from public.commerce_checkout_expire_queue q
            join public.commerce_checkout_attempts a on a.id = q.attempt_id
            where q.processed_at is null
              and a.status::text in ('timed_out','payment_abandoned','expired')
              and coalesce(a.stripe_checkout_session_id,'') not like 'cs_%'
              and coalesce(a.stripe_payment_intent_id,'') not like 'pi_%'
            """
        )
        out["queue_unprocessed_timedout_no_stripe"] = cur.fetchone()[0]

        # unique indexes for idempotency LM-01362
        cur.execute(
            """
            select indexname, indexdef
            from pg_indexes
            where schemaname='public' and tablename='commerce_checkout_attempts'
            order by 1
            """
        )
        out["attempt_indexes"] = [{"name": r[0], "def": r[1]} for r in cur.fetchall()]

        # orphan pago stripe without pi/cs LM-01324
        cur.execute(
            """
            select count(*)::int
            from public.orders
            where status::text ilike '%pago%'
              and coalesce(payment_method,'') ilike '%stripe%'
              and coalesce(stripe_payment_intent_id,'') not like 'pi_%'
              and coalesce(stripe_checkout_session_id,'') not like 'cs_%'
              and created_at > now() - interval '90 days'
            """
        )
        out["orphan_pago_stripe_no_ids_90d"] = cur.fetchone()[0]

    conn.close()
    OUT.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
    print(json.dumps(out, indent=2, default=str)[:6000])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
