#!/usr/bin/env python3
"""Probe checkout zombies: attempts timed_out, holds past TTL, queue without Stripe IDs."""
from __future__ import annotations

import json
import sys
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\checkout_zombies_321.json"
)


def main() -> int:
    conn, where = connect()
    out = {"where": where, "ts": datetime.now(timezone.utc).isoformat()}
    with conn.cursor() as cur:
        # attempt status histogram last 30d
        cur.execute(
            """
            select status, count(*)::int
            from public.checkout_attempts
            where created_at > now() - interval '30 days'
            group by 1 order by 2 desc
            """
        )
        out["attempts_30d"] = {r[0]: r[1] for r in cur.fetchall()}

        cur.execute(
            """
            select count(*)::int
            from public.checkout_attempts
            where status in ('pending','payment_processing','open')
              and created_at < now() - interval '2 hours'
            """
        )
        out["stale_open_attempts_gt_2h"] = cur.fetchone()[0]

        cur.execute(
            """
            select count(*)::int
            from public.checkout_attempts ca
            where ca.status in ('timed_out','payment_abandoned','expired')
              and coalesce(ca.stripe_checkout_session_id, ca.stripe_payment_intent_id) is null
              and ca.created_at > now() - interval '30 days'
            """
        )
        out["timed_out_without_stripe_ids_30d"] = cur.fetchone()[0]

        # holds still active whose attempt is dead
        cur.execute(
            """
            select count(*)::int
            from public.checkout_holds h
            join public.checkout_attempts a on a.id = h.checkout_attempt_id
            where h.released_at is null
              and a.status in ('timed_out','payment_abandoned','expired','cancelled','canceled')
            """
        )
        out["holds_unreleased_on_dead_attempt"] = cur.fetchone()[0]

        # queue rows
        cur.execute(
            """
            select to_regclass('public.checkout_expire_queue') is not null,
                   to_regclass('public.stripe_expire_queue') is not null,
                   to_regclass('public.checkout_session_expire_queue') is not null
            """
        )
        out["queue_tables"] = cur.fetchone()

        # list related tables
        cur.execute(
            """
            select tablename from pg_tables
            where schemaname='public'
              and (tablename like '%checkout%' or tablename like '%expire%' or tablename like '%hold%')
            order by 1
            """
        )
        out["related_tables"] = [r[0] for r in cur.fetchall()]

        # cron jobs mentioning expire
        cur.execute(
            """
            select jobid, jobname, schedule, command
            from cron.job
            where command ilike '%expire%' or jobname ilike '%expire%'
               or command ilike '%checkout%' or jobname ilike '%hold%'
            order by jobid
            """
        )
        out["cron_expire"] = [
            {"id": r[0], "name": r[1], "sched": r[2], "cmd": (r[3] or "")[:200]}
            for r in cur.fetchall()
        ]

        # unique constraint on checkout_attempts idempotency?
        cur.execute(
            """
            select indexname, indexdef
            from pg_indexes
            where schemaname='public' and tablename='checkout_attempts'
            order by 1
            """
        )
        out["checkout_attempts_indexes"] = [
            {"name": r[0], "def": r[1]} for r in cur.fetchall()
        ]

    conn.close()
    OUT.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
    print(json.dumps(out, indent=2, default=str)[:5000])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
