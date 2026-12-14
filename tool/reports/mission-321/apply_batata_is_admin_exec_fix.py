#!/usr/bin/env python3
"""
Fix regression: REVOKE EXECUTE on batata_is_admin from anon broke PUBLIC RLS
policies (products_admin_all / profiles_admin_select) → 42501 on Hub/chat.

Historical contract (mission 270/304): anon+authenticated must EXECUTE
batata_is_admin() so policies evaluate to false for non-admins.
"""
from __future__ import annotations

import json
import sys
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\batata_is_admin_exec_fix_321.json"
)


def main() -> int:
    conn, where = connect()
    out = {"where": where, "ts": datetime.now(timezone.utc).isoformat(), "steps": []}
    with conn.cursor() as cur:
        cur.execute(
            """
            GRANT EXECUTE ON FUNCTION public.batata_is_admin() TO anon;
            GRANT EXECUTE ON FUNCTION public.batata_is_admin() TO authenticated;
            """
        )
        out["steps"].append("GRANT EXECUTE batata_is_admin → anon, authenticated")
        cur.execute(
            """
            select
              has_function_privilege('anon', 'public.batata_is_admin()', 'EXECUTE') as anon_exec,
              has_function_privilege('authenticated', 'public.batata_is_admin()', 'EXECUTE') as auth_exec,
              public.batata_is_admin() as as_current
            """
        )
        r = cur.fetchone()
        out["verify_priv"] = {
            "anon_exec": bool(r[0]),
            "auth_exec": bool(r[1]),
            "as_current": r[2],
        }
        conn.commit()
    conn.close()

    # REST re-probe
    import urllib.error
    import urllib.request

    env = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\live_ops_production.env")
    anon = None
    for line in env.read_text(encoding="utf-8").splitlines():
        if line.strip().startswith("SUPABASE_ANON_KEY"):
            anon = line.split("=", 1)[1].strip().strip('"').strip("'")
            break
    assert anon and "fxdknzrqjenzqcvnwqqq" not in anon
    base = "https://bpmpkzwnrbmuqnhgdscf.supabase.co"

    def get(path: str):
        req = urllib.request.Request(
            base + path,
            headers={
                "apikey": anon,
                "Authorization": f"Bearer {anon}",
                "Accept": "application/json",
            },
        )
        try:
            with urllib.request.urlopen(req, timeout=30) as resp:
                return resp.status, json.loads(resp.read().decode())
        except urllib.error.HTTPError as e:
            body = e.read().decode("utf-8", errors="replace")
            try:
                return e.code, json.loads(body)
            except Exception:
                return e.code, body[:300]

    rest = {}
    for path, label in [
        ("/rest/v1/profiles?select=id,iban,phone&limit=5", "profiles_sensitive"),
        ("/rest/v1/chats?select=id&limit=3", "chats"),
        ("/rest/v1/products?select=id&limit=3", "products"),
    ]:
        status, body = get(path)
        leaked = False
        rows = body if isinstance(body, list) else []
        if isinstance(rows, list):
            for row in rows:
                if isinstance(row, dict):
                    for k in ("iban", "phone", "delivery_phone"):
                        if row.get(k):
                            leaked = True
        rest[label] = {
            "status": status,
            "n": len(rows) if isinstance(rows, list) else None,
            "leaked": leaked,
            "body": body if not isinstance(body, list) else rows[:3],
        }
    out["rest_after"] = rest
    OUT.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(json.dumps(out, indent=2)[:4000])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
