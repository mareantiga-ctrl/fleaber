#!/usr/bin/env python3
"""PROD: expire stale payment_processing attempts past expires_at (no paid order)."""
from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect  # noqa: E402

OUT = Path(__file__).resolve().parent / "provas" / "clear_stale_attempt_321.json"


def main() -> int:
    apply = "--apply" in sys.argv
    conn, where = connect()
    out: dict = {"where": where, "apply": apply}
    try:
        with conn.cursor() as cur:
            cur.execute(
                """
                select id, status, created_at, expires_at,
                       stripe_checkout_session_id
                from commerce_checkout_attempts
                where status = 'payment_processing'
                  and expires_at < now()
                order by created_at
                """
            )
            cols = [d[0] for d in cur.description]
            stale = [dict(zip(cols, r)) for r in cur.fetchall()]
            out["stale_before"] = stale
            if apply and stale:
                ids = [r["id"] for r in stale]
                cur.execute(
                    """
                    update commerce_checkout_attempts
                    set status = 'timed_out',
                        stripe_checkout_session_id = null,
                        updated_at = now()
                    where id = any(%s::uuid[])
                      and status = 'payment_processing'
                      and expires_at < now()
                    returning id, status
                    """,
                    (ids,),
                )
                out["updated"] = [
                    dict(zip([d[0] for d in cur.description], r))
                    for r in cur.fetchall()
                ]
                conn.commit()
            else:
                out["updated"] = []
            cur.execute(
                """
                select count(*) from commerce_checkout_attempts
                where status = 'payment_processing' and expires_at < now()
                """
            )
            out["stale_after"] = cur.fetchone()[0]
    finally:
        conn.close()
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
    print(json.dumps(out, indent=2, default=str))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
