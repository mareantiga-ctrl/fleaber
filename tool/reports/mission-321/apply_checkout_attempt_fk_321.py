#!/usr/bin/env python3
"""Apply LM-01339/01402 migration on PROD via CredMan."""
from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect  # noqa: E402

MIG = (
    ROOT
    / "supabase"
    / "migrations"
    / "20261214130000_c1_321_checkout_attempt_fk_quote_bind_batata.sql"
)


def main() -> int:
    dry = "--dry-run" in sys.argv
    sql = MIG.read_text(encoding="utf-8")
    conn, where = connect()
    out: dict = {"where": where, "mig": MIG.name, "dry": dry}
    try:
        if dry:
            out["bytes"] = len(sql)
        else:
            with conn.cursor() as cur:
                cur.execute(sql)
            out["applied"] = True
        with conn.cursor() as cur:
            cur.execute(
                """
                select pg_get_constraintdef(c.oid)
                from pg_constraint c
                join pg_class t on t.oid = c.conrelid
                join pg_namespace n on n.oid = t.relnamespace
                where n.nspname = 'public'
                  and t.relname = 'orders'
                  and c.contype = 'f'
                  and pg_get_constraintdef(c.oid) ilike '%checkout_attempt%'
                """
            )
            out["orders_fk"] = [r[0] for r in cur.fetchall()]
            cur.execute(
                """
                select pg_get_functiondef(p.oid)
                from pg_proc p
                join pg_namespace n on n.oid = p.pronamespace
                where n.nspname = 'public'
                  and p.proname = 'batata_live_bag_claim_quote_for_checkout'
                limit 1
                """
            )
            body = cur.fetchone()[0]
            out["claim_requires_attempt"] = "missing_checkout_attempt" in body
            out["claim_coalesce_bind"] = "coalesce(p_checkout_attempt_id" in body
    finally:
        conn.close()

    dest = (
        ROOT
        / "tool"
        / "reports"
        / "mission-321"
        / "provas"
        / "checkout_attempt_fk_applied_321.json"
    )
    dest.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(json.dumps(out, indent=2))
    return 0 if out.get("orders_fk") and out.get("claim_requires_attempt") else 1


if __name__ == "__main__":
    raise SystemExit(main())
