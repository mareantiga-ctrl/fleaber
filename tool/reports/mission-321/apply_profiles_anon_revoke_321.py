#!/usr/bin/env python3
"""Apply LM-01335: REVOKE anon SELECT on profiles (+ scope admin policy); re-probe REST."""
from __future__ import annotations

import json
import sys
import urllib.error
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\lm01335_profiles_anon_revoke_321.json"
)
MIG = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\supabase\migrations\20261214121000_c1_321_profiles_anon_no_select_sensitive_batata.sql"
)


def main() -> int:
    sql = MIG.read_text(encoding="utf-8")
    conn, where = connect()
    out = {"where": where, "ts": datetime.now(timezone.utc).isoformat()}
    with conn.cursor() as cur:
        cur.execute(sql)
        conn.commit()
        cur.execute(
            """
            select grantee, privilege_type
            from information_schema.role_table_grants
            where table_schema='public' and table_name='profiles'
              and grantee='anon'
            order by 2
            """
        )
        out["profiles_anon_table"] = [{"priv": r[1]} for r in cur.fetchall()]
        cur.execute(
            """
            select column_name, privilege_type
            from information_schema.column_privileges
            where table_schema='public' and table_name='profiles'
              and grantee='anon' and column_name in ('iban','phone','id')
            order by 1,2
            """
        )
        out["profiles_anon_cols"] = [
            {"col": r[0], "priv": r[1]} for r in cur.fetchall()
        ]
        cur.execute(
            """
            select grantee, privilege_type
            from information_schema.role_table_grants
            where table_schema='public' and table_name='orders' and grantee='anon'
            order by 2
            """
        )
        out["orders_anon_table"] = [{"priv": r[1]} for r in cur.fetchall()]
    conn.close()

    env = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\live_ops_production.env")
    anon = None
    for line in env.read_text(encoding="utf-8").splitlines():
        if line.strip().startswith("SUPABASE_ANON_KEY"):
            anon = line.split("=", 1)[1].strip().strip('"').strip("'")
            break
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
                return e.code, body[:400]

    rest = {}
    for path, label in [
        ("/rest/v1/profiles?select=id,iban,phone&limit=5", "profiles_sensitive"),
        ("/rest/v1/hub_profiles_public?select=id,phone_verified&limit=3", "hub_profiles_public"),
        ("/rest/v1/products?select=id&limit=2", "products"),
        ("/rest/v1/chats?select=id&limit=2", "chats"),
        ("/rest/v1/orders?select=id,delivery_phone&limit=3", "orders"),
    ]:
        status, body = get(path)
        leaked = False
        if isinstance(body, list):
            for row in body:
                if isinstance(row, dict):
                    for k in ("iban", "phone", "delivery_phone"):
                        if row.get(k):
                            leaked = True
        rest[label] = {
            "status": status,
            "leaked": leaked,
            "n": len(body) if isinstance(body, list) else None,
            "body": body if not isinstance(body, list) else body[:2],
        }
    out["rest"] = rest
    OUT.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
    print(json.dumps(out, indent=2, default=str)[:4500])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
