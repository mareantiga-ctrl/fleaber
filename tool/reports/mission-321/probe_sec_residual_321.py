#!/usr/bin/env python3
"""Residual security probes for E373 code_priority LMs (PROD CredMan)."""
from __future__ import annotations

import json
import sys
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect  # noqa: E402

OUT = ROOT / "tool" / "reports" / "mission-321" / "provas" / "sec_residual_321.json"


def main() -> int:
    conn, where = connect()
    out: dict = {"where": where, "ts": datetime.now(timezone.utc).isoformat(), "checks": []}
    with conn.cursor() as cur:
        # LM-01335 — anon column privileges on sensitive cols
        cur.execute(
            """
            select table_schema, table_name, column_name, privilege_type, grantee
            from information_schema.column_privileges
            where grantee in ('anon','public')
              and privilege_type in ('SELECT','INSERT','UPDATE')
              and (
                column_name ilike '%iban%'
                or column_name ilike '%phone%'
                or column_name ilike '%nif%'
                or column_name ilike '%tax%'
              )
            order by 1,2,3
            limit 80
            """
        )
        cols = [
            {
                "schema": r[0],
                "table": r[1],
                "column": r[2],
                "priv": r[3],
                "grantee": r[4],
            }
            for r in cur.fetchall()
        ]
        out["checks"].append(
            {
                "id": "LM-01335-anon-sensitive-cols",
                "count": len(cols),
                "rows": cols,
                "result": "FAIL" if cols else "PASS",
            }
        )

        # LM-01555 — raffle sync EXECUTE for anon/auth
        cur.execute(
            """
            select n.nspname, p.proname,
                   has_function_privilege('anon', p.oid, 'EXECUTE') as anon_exec,
                   has_function_privilege('authenticated', p.oid, 'EXECUTE') as auth_exec
            from pg_proc p
            join pg_namespace n on n.oid = p.pronamespace
            where p.proname = 'batata_live_raffle_sync_product_qty'
            """
        )
        rows = cur.fetchall()
        out["checks"].append(
            {
                "id": "LM-01555-raffle-sync-exec",
                "rows": [
                    {
                        "schema": r[0],
                        "fn": r[1],
                        "anon_exec": bool(r[2]),
                        "auth_exec": bool(r[3]),
                    }
                    for r in rows
                ],
                "result": (
                    "FAIL"
                    if any(bool(r[2]) or bool(r[3]) for r in rows)
                    else ("PASS" if rows else "N/A")
                ),
            }
        )

        # LM-01377 sample — count anon-executable batata_* 
        cur.execute(
            """
            select count(*) from pg_proc p
            join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public'
              and p.proname like 'batata_%%'
              and has_function_privilege('anon', p.oid, 'EXECUTE')
            """
        )
        out["checks"].append(
            {
                "id": "LM-01377-anon-batata-exec-count",
                "count": int(cur.fetchone()[0]),
            }
        )

        # chat preview 42501 — does anon/auth have SELECT on chat preview views?
        cur.execute(
            """
            select c.relname, c.relkind,
                   has_table_privilege('anon', c.oid, 'SELECT') as anon_sel,
                   has_table_privilege('authenticated', c.oid, 'SELECT') as auth_sel,
                   c.relrowsecurity as rls,
                   c.relforcerowsecurity as force_rls
            from pg_class c
            join pg_namespace n on n.oid = c.relnamespace
            where n.nspname = 'public'
              and c.relname in ('chats','chat_messages','chat_previews','v_chat_preview')
            """
        )
        out["checks"].append(
            {
                "id": "LM-01189-chat-priv",
                "rows": [
                    {
                        "name": r[0],
                        "kind": r[1],
                        "anon_sel": bool(r[2]),
                        "auth_sel": bool(r[3]),
                        "rls": bool(r[4]),
                        "force_rls": bool(r[5]),
                    }
                    for r in cur.fetchall()
                ],
            }
        )

    conn.close()
    OUT.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(json.dumps(out, indent=2)[:4000])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
