#!/usr/bin/env python3
"""Can anon role actually read sensitive columns via RLS?"""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\anon_sensitive_read_321.json"
)


def main() -> int:
    conn, where = connect()
    out = {"where": where, "tests": []}
    with conn.cursor() as cur:
        # Use SET ROLE anon if possible (superuser CredMan)
        cur.execute("select current_user, session_user")
        out["as"] = list(cur.fetchone())
        try:
            cur.execute("set local role anon")
            cur.execute("select count(*) from public.profiles")
            n = int(cur.fetchone()[0])
            out["tests"].append({"q": "profiles count as anon", "n": n, "ok": True})
            try:
                cur.execute(
                    "select id::text, left(coalesce(iban,''),8), left(coalesce(phone,''),8) from public.profiles limit 3"
                )
                rows = cur.fetchall()
                out["tests"].append(
                    {
                        "q": "profiles iban/phone as anon",
                        "rows": [list(r) for r in rows],
                        "leaked": any((r[1] or r[2]) for r in rows),
                    }
                )
            except Exception as e:
                out["tests"].append(
                    {"q": "profiles iban/phone as anon", "error": str(e)[:200]}
                )
            try:
                cur.execute(
                    "select id::text, left(coalesce(delivery_phone,''),8) from public.orders limit 3"
                )
                rows = cur.fetchall()
                out["tests"].append(
                    {
                        "q": "orders delivery_phone as anon",
                        "rows": [list(r) for r in rows],
                        "leaked": any(bool(r[1]) for r in rows),
                    }
                )
            except Exception as e:
                out["tests"].append(
                    {"q": "orders delivery_phone as anon", "error": str(e)[:200]}
                )
        except Exception as e:
            out["tests"].append({"q": "set role anon", "error": str(e)[:300]})
        finally:
            cur.execute("reset role")
    conn.close()
    OUT.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(json.dumps(out, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
