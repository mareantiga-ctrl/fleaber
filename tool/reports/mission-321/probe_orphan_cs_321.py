#!/usr/bin/env python3
"""Probe cancelled orders still carrying Stripe CS ids (orphan-session FAIL_ATUAL)."""
from __future__ import annotations

import json
import sys
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect  # noqa: E402

OUT = ROOT / "tool" / "reports" / "mission-321" / "provas" / "orphan_cs_probe_321.json"


def main() -> int:
    conn, where = connect()
    out: dict = {"where": where, "ts": datetime.now(timezone.utc).isoformat()}
    with conn.cursor() as cur:
        cur.execute(
            """
            select count(*) from public.orders o
            where o.status ilike 'cancel%%'
              and o.created_at > now() - interval '30 days'
              and nullif(trim(coalesce(o.stripe_checkout_session_id,'')),'') is not null
            """
        )
        out["cancelled_with_cs_30d"] = int(cur.fetchone()[0])
        cur.execute(
            """
            select o.id::text, o.status,
                   left(coalesce(o.stripe_checkout_session_id,''), 24),
                   o.created_at::text
            from public.orders o
            where o.status ilike 'cancel%%'
              and o.created_at > now() - interval '14 days'
              and nullif(trim(coalesce(o.stripe_checkout_session_id,'')),'') is not null
            order by o.created_at desc
            limit 10
            """
        )
        out["samples_14d"] = [
            {"id": r[0], "status": r[1], "cs_prefix": r[2], "created_at": r[3]}
            for r in cur.fetchall()
        ]
        cur.execute(
            """
            select count(*) from public.commerce_checkout_attempts
            where status in ('payment_processing','pending','requires_action')
              and coalesce(expires_at, created_at + interval '1 hour') < now()
            """
        )
        out["expired_open_attempts"] = int(cur.fetchone()[0])
    conn.close()
    OUT.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(json.dumps(out, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
