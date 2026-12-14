#!/usr/bin/env python3
"""LM-01237 / 01571 — sample authenticated EXECUTE on money/write SECDEF RPCs."""
from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect  # noqa: E402

FUNCS = [
    "batata_credit_wallet_once",
    "batata_record_buyer_refund_ledger",
    "batata_restore_stock_on_stripe_refund",
    "batata_wallet_payout_debit",
    "batata_liquidate_order_commission",
    "batata_orders_mark_pago",
    "batata_settle_order_from_stripe",
    "batata_commerce_guest_sessions_purge_expired",
    "batata_generate_auto_feedback",
    "batata_live_bag_claim_quote_for_checkout",
    "batata_commerce_checkout_begin",
]


def main() -> int:
    conn, where = connect()
    out: dict = {"where": where, "funcs": {}}
    try:
        with conn.cursor() as cur:
            for fn in FUNCS:
                cur.execute(
                    """
                    select
                      has_function_privilege('anon', p.oid, 'EXECUTE') as anon_exec,
                      has_function_privilege('authenticated', p.oid, 'EXECUTE') as auth_exec,
                      has_function_privilege('service_role', p.oid, 'EXECUTE') as service_exec
                    from pg_proc p
                    join pg_namespace n on n.oid = p.pronamespace
                    where n.nspname = 'public' and p.proname = %s
                    order by p.oid
                    limit 1
                    """,
                    (fn,),
                )
                row = cur.fetchone()
                out["funcs"][fn] = (
                    {
                        "anon": bool(row[0]),
                        "authenticated": bool(row[1]),
                        "service_role": bool(row[2]),
                    }
                    if row
                    else None
                )
            money_auth = [
                k
                for k, v in out["funcs"].items()
                if v
                and v["authenticated"]
                and k
                in {
                    "batata_credit_wallet_once",
                    "batata_record_buyer_refund_ledger",
                    "batata_restore_stock_on_stripe_refund",
                    "batata_wallet_payout_debit",
                    "batata_liquidate_order_commission",
                    "batata_orders_mark_pago",
                    "batata_settle_order_from_stripe",
                    "batata_commerce_guest_sessions_purge_expired",
                    "batata_generate_auto_feedback",
                }
            ]
            out["money_ops_still_auth_exec"] = money_auth
    finally:
        conn.close()

    dest = ROOT / "tool/reports/mission-321/provas/authenticated_write_rpcs_321.json"
    dest.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(json.dumps(out, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
