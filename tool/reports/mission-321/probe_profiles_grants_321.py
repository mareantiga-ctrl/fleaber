#!/usr/bin/env python3
"""Inspect profiles/orders privileges for anon; prepare column-restricted SELECT."""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\profiles_grants_321.json"
)


def main() -> int:
    conn, where = connect()
    out = {"where": where}
    with conn.cursor() as cur:
        cur.execute(
            """
            select grantee, privilege_type, is_grantable
            from information_schema.role_table_grants
            where table_schema='public' and table_name='profiles'
              and grantee in ('anon','authenticated','PUBLIC')
            order by 1,2
            """
        )
        out["table_grants"] = [
            {"grantee": r[0], "priv": r[1], "grantable": r[2]} for r in cur.fetchall()
        ]
        cur.execute(
            """
            select grantee, column_name, privilege_type
            from information_schema.column_privileges
            where table_schema='public' and table_name='profiles'
              and grantee in ('anon','authenticated','PUBLIC')
              and column_name in (
                'iban','phone','phone_verified','phone_verified_at',
                'email','full_name','display_name','avatar_url','id','username'
              )
            order by 1,2,3
            """
        )
        out["col_grants_sample"] = [
            {"grantee": r[0], "col": r[1], "priv": r[2]} for r in cur.fetchall()
        ]
        cur.execute(
            """
            select column_name, data_type
            from information_schema.columns
            where table_schema='public' and table_name='profiles'
            order by ordinal_position
            """
        )
        out["all_columns"] = [{"name": r[0], "type": r[1]} for r in cur.fetchall()]
        cur.execute(
            """
            select polname, polcmd, polroles::regrole[], pg_get_expr(polqual, polrelid)
            from pg_policy
            where polrelid='public.profiles'::regclass
            order by 1
            """
        )
        out["policies"] = [
            {
                "name": r[0],
                "cmd": r[1],
                "roles": [str(x) for x in (r[2] or [])],
                "qual": r[3],
            }
            for r in cur.fetchall()
        ]
        # orders delivery_phone
        cur.execute(
            """
            select grantee, privilege_type
            from information_schema.role_table_grants
            where table_schema='public' and table_name='orders'
              and grantee in ('anon','authenticated','PUBLIC')
            order by 1,2
            """
        )
        out["orders_table_grants"] = [
            {"grantee": r[0], "priv": r[1]} for r in cur.fetchall()
        ]
    conn.close()
    OUT.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
    print(json.dumps({k: out[k] for k in ("where", "table_grants", "col_grants_sample", "policies")}, indent=2, default=str)[:5000])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
