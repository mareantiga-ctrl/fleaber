#!/usr/bin/env python3
"""Defensive RT sample — grants / RLS sensitive surfaces (read-only)."""
from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect  # noqa: E402

OUT = Path(__file__).resolve().parent / "provas" / "rt_security_sample_321.json"


def main() -> int:
    conn, where = connect()
    out: dict = {"where": where, "checks": []}
    try:
        with conn.cursor() as cur:
            # Table GRANT to anon is common under Supabase; FORCE RLS is the gate.
            for table in ("products", "orders", "chats", "chat_messages"):
                cur.execute(
                    """
                    select c.relrowsecurity, c.relforcerowsecurity,
                           has_table_privilege('anon', %s, 'UPDATE'),
                           has_table_privilege('anon', %s, 'DELETE'),
                           has_table_privilege('anon', %s, 'INSERT')
                    from pg_class c
                    join pg_namespace n on n.oid = c.relnamespace
                    where n.nspname = 'public' and c.relname = %s
                    """,
                    (f"public.{table}", f"public.{table}", f"public.{table}", table),
                )
                rls, force, u, d, i = cur.fetchone()
                out["checks"].append(
                    {
                        "id": f"RT-ANON-PRIV-{table}",
                        "result": "PASS" if (rls and force) else "FAIL",
                        "rls": rls,
                        "force_rls": force,
                        "anon_update_grant": u,
                        "anon_delete_grant": d,
                        "anon_insert_grant": i,
                        "note": "GRANT may be true; FORCE RLS required",
                    }
                )
            # refund / payout edges: sensitive RPCs
            cur.execute(
                """
                select p.proname,
                       has_function_privilege('anon', p.oid, 'EXECUTE') as anon_exec,
                       has_function_privilege('authenticated', p.oid, 'EXECUTE') as auth_exec
                from pg_proc p
                join pg_namespace n on n.oid = p.pronamespace
                where n.nspname = 'public'
                  and p.proname in (
                    'batata_generate_auto_feedback',
                    'admin_refund_order',
                    'seller_refund_order'
                  )
                order by 1
                """
            )
            for name, anon_e, auth_e in cur.fetchall():
                out["checks"].append(
                    {
                        "id": f"RT-FN-{name}",
                        "result": "PASS" if not anon_e else "FAIL",
                        "anon_exec": anon_e,
                        "auth_exec": auth_e,
                    }
                )
            # draft constraint present
            cur.execute(
                """
                select 1 from pg_constraint
                where conname = 'products_draft_not_listed_chk'
                """
            )
            out["checks"].append(
                {
                    "id": "RT-DRAFT-NOT-LISTED-CHK",
                    "result": "PASS" if cur.fetchone() else "FAIL",
                }
            )
            # stock held after cancelled (sample 7d)
            cur.execute(
                """
                select count(*) from orders o
                where lower(coalesce(o.status,'')) in (
                  'cancelado','cancelada','cancelled','canceled'
                )
                and o.created_at > now() - interval '7 days'
                and coalesce(o.stripe_checkout_session_id,'') <> ''
                """
            )
            n = cur.fetchone()[0]
            out["checks"].append(
                {
                    "id": "RT-CANCELLED-CS-LEFTOVER-7D",
                    "result": "PASS" if n == 0 else "FAIL",
                    "count": n,
                }
            )
    finally:
        conn.close()

    fails = [c for c in out["checks"] if c.get("result") == "FAIL"]
    out["summary"] = {"n": len(out["checks"]), "fails": len(fails)}
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
    print(json.dumps(out, indent=2, default=str))
    return 1 if fails else 0


if __name__ == "__main__":
    raise SystemExit(main())
