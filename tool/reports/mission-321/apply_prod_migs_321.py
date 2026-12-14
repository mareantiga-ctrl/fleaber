#!/usr/bin/env python3
"""PROD-only: apply Mission 321 migrations via CredMan FleaberProdPostgres."""
from __future__ import annotations

import sys
from pathlib import Path

# tool/reports may be a junction; pin repo root explicitly.
ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect  # noqa: E402

MIGS = [
    ROOT
    / "supabase"
    / "migrations"
    / "20261214090000_c1_321_hub_live_items_product_id_batata.sql",
    ROOT
    / "supabase"
    / "migrations"
    / "20261214091000_c1_321_auto_feedback_cron_batata.sql",
    ROOT
    / "supabase"
    / "migrations"
    / "20261214093000_c1_321_draft_not_listed_batata.sql",
]


def main() -> int:
    dry = "--dry-run" in sys.argv
    conn, where = connect()
    print("CONNECTED", where)
    try:
        with conn.cursor() as cur:
            cur.execute("select current_database(), current_user")
            print("connected", cur.fetchone())
        for path in MIGS:
            sql = path.read_text(encoding="utf-8")
            print("MIG", path.name, "bytes", len(sql), "dry" if dry else "APPLY")
            if dry:
                continue
            with conn.cursor() as cur:
                cur.execute(sql)
            print("OK", path.name)
        if not dry:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    select column_name
                    from information_schema.columns
                    where table_schema='public'
                      and table_name='hub_live_items_public'
                      and column_name in ('product_id','checkout_product_id')
                    order by 1
                    """
                )
                print("view_cols", [r[0] for r in cur.fetchall()])
                cur.execute(
                    """
                    select jobname, schedule, active
                    from cron.job
                    where jobname = 'batata-auto-feedback-48h'
                    """
                )
                print("cron", cur.fetchall())
    finally:
        conn.close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
