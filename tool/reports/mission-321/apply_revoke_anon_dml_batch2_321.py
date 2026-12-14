#!/usr/bin/env python3
"""Apply LM-01223 batch-2 anon DML REVOKE on PROD; verify."""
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
    / "20261214112000_c1_321_revoke_anon_dml_commerce_batch_batata.sql"
)
OUT = (
    ROOT
    / "tool"
    / "reports"
    / "mission-321"
    / "provas"
    / "rt_revoke_anon_dml_batch2_321.json"
)
TABLES = [
    "product_offers",
    "product_bundles",
    "seller_bundle_discounts",
    "live_reservation_requests",
    "live_items",
    "favorites",
    "follows",
    "reviews",
    "order_disputes",
    "order_dispute_replies",
    "user_notifications",
    "wallets",
    "wallet_transactions",
    "wallet_payout_ledger",
    "stripe_checkout_events",
    "live_tips",
    "profiles",
]


def privs(cur, table: str) -> dict:
    cur.execute(
        """
        select
          has_table_privilege('anon', %s::regclass, 'SELECT'),
          has_table_privilege('anon', %s::regclass, 'INSERT'),
          has_table_privilege('anon', %s::regclass, 'UPDATE'),
          has_table_privilege('anon', %s::regclass, 'DELETE')
        """,
        (f"public.{table}",) * 4,
    )
    s, i, u, d = cur.fetchone()
    return {
        "select": bool(s),
        "insert": bool(i),
        "update": bool(u),
        "delete": bool(d),
    }


def main() -> int:
    dry = "--dry-run" in sys.argv
    conn, where = connect()
    out: dict = {
        "where": where,
        "ts": datetime.now(timezone.utc).isoformat(),
        "migration": MIG.name,
        "dry": dry,
    }
    try:
        with conn.cursor() as cur:
            out["before"] = {t: privs(cur, t) for t in TABLES}
            if not dry:
                cur.execute(MIG.read_text(encoding="utf-8"))
            out["applied"] = not dry
            out["after"] = {t: privs(cur, t) for t in TABLES}
        fails = [
            t
            for t in TABLES
            if out["after"][t]["insert"]
            or out["after"][t]["update"]
            or out["after"][t]["delete"]
        ]
        out["result"] = "PASS" if (not fails and not dry) or (dry and fails) else (
            "PASS" if not fails else "FAIL"
        )
        if dry:
            out["result"] = "DRY"
        elif fails:
            out["result"] = "FAIL"
        else:
            out["result"] = "PASS"
        out["fails"] = fails
        OUT.write_text(json.dumps(out, indent=2), encoding="utf-8")
        print(json.dumps({"result": out["result"], "fails": fails, "n": len(TABLES)}, indent=2))
        return 0 if out["result"] in ("PASS", "DRY") else 2
    finally:
        conn.close()


if __name__ == "__main__":
    raise SystemExit(main())
