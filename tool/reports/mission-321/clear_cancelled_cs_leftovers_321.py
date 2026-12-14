#!/usr/bin/env python3
"""PROD: null stripe_checkout_session_id on terminal-cancelled orders (leftovers)."""
from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect  # noqa: E402


def main() -> int:
    conn, where = connect()
    out: dict = {"where": where}
    try:
        with conn.cursor() as cur:
            cur.execute(
                """
                select id::text, status, left(stripe_checkout_session_id, 12) as cs_prefix
                from orders
                where lower(coalesce(status,'')) in (
                  'cancelado','cancelada','cancelled','canceled','cancelado_reembolsado'
                )
                and stripe_checkout_session_id is not null
                and created_at > now() - interval '30 days'
                order by created_at desc
                limit 50
                """
            )
            before = cur.fetchall()
            out["before"] = [
                {"id": r[0], "status": r[1], "cs": r[2]} for r in before
            ]
            cur.execute(
                """
                update orders
                set stripe_checkout_session_id = null
                where lower(coalesce(status,'')) in (
                  'cancelado','cancelada','cancelled','canceled','cancelado_reembolsado'
                )
                and stripe_checkout_session_id is not null
                and created_at > now() - interval '30 days'
                returning id::text
                """
            )
            out["cleared_ids"] = [r[0] for r in cur.fetchall()]
            out["cleared_count"] = len(out["cleared_ids"])
    finally:
        conn.close()
    path = (
        ROOT
        / "tool"
        / "reports"
        / "mission-321"
        / "provas"
        / "clear_cancelled_cs_leftovers_321.json"
    )
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(out, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(out, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
