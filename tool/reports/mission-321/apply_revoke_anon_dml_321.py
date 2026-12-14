#!/usr/bin/env python3
"""Apply LM-01179/01223 anon DML REVOKE on PROD via CredMan; verify grants."""
from __future__ import annotations

import json
import sys
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect  # noqa: E402

MIG = (
    ROOT
    / "supabase"
    / "migrations"
    / "20261214110000_c1_321_revoke_anon_dml_products_chats_batata.sql"
)
OUT = ROOT / "tool" / "reports" / "mission-321" / "provas" / "rt_revoke_anon_dml_321.json"


def privs(cur, table: str) -> dict:
    cur.execute(
        """
        select
          has_table_privilege('anon', %s::regclass, 'SELECT'),
          has_table_privilege('anon', %s::regclass, 'INSERT'),
          has_table_privilege('anon', %s::regclass, 'UPDATE'),
          has_table_privilege('anon', %s::regclass, 'DELETE'),
          has_table_privilege('anon', %s::regclass, 'TRUNCATE')
        """,
        (f"public.{table}",) * 5,
    )
    s, i, u, d, t = cur.fetchone()
    return {
        "select": bool(s),
        "insert": bool(i),
        "update": bool(u),
        "delete": bool(d),
        "truncate": bool(t),
    }


def main() -> int:
    dry = "--dry-run" in sys.argv
    conn, where = connect()
    tables = ("products", "chats", "chat_messages")
    out: dict = {
        "where": where,
        "ts": datetime.now(timezone.utc).isoformat(),
        "migration": MIG.name,
        "dry": dry,
    }
    try:
        with conn.cursor() as cur:
            out["before"] = {t: privs(cur, t) for t in tables}
            sql = MIG.read_text(encoding="utf-8")
            if dry:
                out["applied"] = False
            else:
                cur.execute(sql)
                out["applied"] = True
            out["after"] = {t: privs(cur, t) for t in tables}
            # anon still cannot update products (belt)
            cur.execute("select id from public.products limit 1")
            pid = cur.fetchone()[0]
            cur.execute("begin")
            cur.execute("set local role anon")
            try:
                cur.execute(
                    "update public.products set title = title where id = %s returning id",
                    (pid,),
                )
                out["anon_update_products_rows"] = len(cur.fetchall())
            except Exception as e:
                out["anon_update_products_err"] = f"{type(e).__name__}: {e}"
            cur.execute("rollback")

        fails = []
        for t in tables:
            a = out["after"][t]
            if a["insert"] or a["update"] or a["delete"]:
                fails.append(f"{t}_dml_still_granted")
            if t == "products" and not a["select"]:
                fails.append("products_select_revoked")
        out["result"] = "PASS" if not fails else "FAIL"
        out["fails"] = fails
        OUT.write_text(json.dumps(out, indent=2), encoding="utf-8")
        print(json.dumps(out, indent=2))
        return 0 if out["result"] == "PASS" else 2
    finally:
        conn.close()


if __name__ == "__main__":
    raise SystemExit(main())
