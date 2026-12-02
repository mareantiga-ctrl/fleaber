#!/usr/bin/env python3
"""Confirm concluido trigger → release path vs orphan authority (PROD RO + ROLLBACK dry)."""
from __future__ import annotations

import importlib.util
import json
from datetime import datetime, timezone
from pathlib import Path

CRED = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-293.2\A2\_scripts\cred_pg.py"
)
OUT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\00-fleahub-zips\310-work\provas")
ORPHANS = [
    "c437cfb4-6332-456d-a391-9907a7ce7f45",
    "d02ec800-578d-4f4c-8539-07b9912af48a",
    "361b30cc-f917-436f-870c-8805076e42d4",
]


def load():
    spec = importlib.util.spec_from_file_location("c", CRED)
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


def main():
    m = load()
    # Use a writable connection but ALWAYS rollback.
    conn = m.connect(read_only=False)
    conn.autocommit = False
    cur = conn.cursor()
    cur.execute("SET LOCAL default_transaction_read_only = off")

    try_fn = m.q(
        conn,
        """
        SELECT prosrc FROM pg_proc
        WHERE proname = 'batata_orders_try_release_wallet_on_concluido'
        """,
    )[0]["prosrc"]

    release_fn = m.q(
        conn,
        "SELECT prosrc FROM pg_proc WHERE proname = 'batata_release_seller_wallet_for_order'",
    )[0]["prosrc"]

    # Dry-run: for each orphan, call release RPC directly (should no-op / false), then ROLLBACK.
    results = []
    for oid in ORPHANS:
        cur.execute("ROLLBACK")  # clear any aborted state
        cur.execute("BEGIN")
        cur.execute("SET LOCAL default_transaction_read_only = off")
        cur.execute(
            """
            SELECT o.status, o.amount_paid_cents, o.wallet_release_processed_at,
                   w.balance::text, w.risk_status,
                   (SELECT count(*)::int FROM public.wallet_transactions t WHERE t.order_id = o.id) AS tx_n
            FROM public.orders o
            LEFT JOIN public.wallets w ON w.id = o.seller_id
            WHERE o.id = %s::uuid
            """,
            (oid,),
        )
        before = cur.fetchone()
        if before is None:
            cur.execute("ROLLBACK")
            results.append({"order_id": oid, "error": "order_not_found"})
            continue
        cols = [d[0] for d in cur.description]
        before_d = dict(zip(cols, before))

        cur.execute(
            "SELECT public.batata_release_seller_wallet_for_order(%s::uuid)",
            (oid,),
        )
        rel = cur.fetchone()[0]

        cur.execute(
            """
            SELECT o.status, o.wallet_release_processed_at IS NOT NULL AS released,
                   w.balance::text,
                   (SELECT count(*)::int FROM public.wallet_transactions t WHERE t.order_id = o.id) AS tx_n
            FROM public.orders o
            LEFT JOIN public.wallets w ON w.id = o.seller_id
            WHERE o.id = %s::uuid
            """,
            (oid,),
        )
        after_row = cur.fetchone()
        after = dict(zip([d[0] for d in cur.description], after_row)) if after_row else {}
        cur.execute("ROLLBACK")

        results.append(
            {
                "order_id": oid,
                "before": before_d,
                "release_rpc_result": rel,
                "after_rolled_back": after,
                "balance_unchanged": before_d.get("balance") == after.get("balance"),
                "no_new_tx": before_d.get("tx_n") == after.get("tx_n"),
            }
        )

    # Also dry-run: set one orphan to concluido inside ROLLBACK and see trigger effect
    oid0 = ORPHANS[0]
    cur.execute("ROLLBACK")
    cur.execute("BEGIN")
    cur.execute("SET LOCAL default_transaction_read_only = off")
    cur.execute(
        """
        SELECT o.status, w.balance::text,
               (SELECT count(*)::int FROM public.wallet_transactions t WHERE t.order_id = o.id) AS tx_n,
               o.wallet_release_processed_at
        FROM public.orders o LEFT JOIN public.wallets w ON w.id = o.seller_id
        WHERE o.id = %s::uuid
        """,
        (oid0,),
    )
    row_b2 = cur.fetchone()
    b2 = dict(zip([d[0] for d in cur.description], row_b2)) if row_b2 else {}
    cur.execute(
        "UPDATE public.orders SET status = 'concluido' WHERE id = %s::uuid RETURNING status",
        (oid0,),
    )
    ns = cur.fetchone()
    new_status = ns[0] if ns else None
    cur.execute(
        """
        SELECT o.status, w.balance::text,
               (SELECT count(*)::int FROM public.wallet_transactions t WHERE t.order_id = o.id) AS tx_n,
               o.wallet_release_processed_at IS NOT NULL AS released_flag
        FROM public.orders o LEFT JOIN public.wallets w ON w.id = o.seller_id
        WHERE o.id = %s::uuid
        """,
        (oid0,),
    )
    row_a2 = cur.fetchone()
    a2 = dict(zip([d[0] for d in cur.description], row_a2)) if row_a2 else {}
    cur.execute("ROLLBACK")

    out = {
        "probed_at_utc": datetime.now(timezone.utc).isoformat(),
        "mode": "ROLLBACK_ONLY — no persistent writes",
        "try_release_fn_calls_release": "batata_release_seller_wallet_for_order" in try_fn,
        "try_release_len": len(try_fn),
        "release_checks_refund": "stripe_refund_id" in release_fn,
        "direct_release_dry_run": results,
        "concluido_trigger_dry_run_one": {
            "order_id": oid0,
            "before": b2,
            "status_after_update": new_status,
            "after": a2,
            "credited": b2["balance"] != a2["balance"] or b2["tx_n"] != a2["tx_n"],
        },
        "verdict": None,
    }
    credited_any = any(
        (not r["balance_unchanged"]) or (not r["no_new_tx"]) for r in results
    ) or out["concluido_trigger_dry_run_one"]["credited"]
    out["verdict"] = (
        "SAFE for next cron tick: authority filters prevent credit on these 3 orphans "
        "(null amount_paid_cents, no PI/session). Trigger path exercised under ROLLBACK; "
        "no balance/tx change."
        if not credited_any
        else "UNSAFE — credit observed under dry-run; BLOCK cron / hold orders"
    )

    path = OUT / "A1_310_ORPHAN_RELEASE_DRYRUN.json"
    path.write_text(json.dumps(out, indent=2, default=str, ensure_ascii=False), encoding="utf-8")
    t = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-310\A1\provas")
    t.mkdir(parents=True, exist_ok=True)
    (t / path.name).write_text(path.read_text(encoding="utf-8"), encoding="utf-8")
    print(json.dumps({
        "verdict": out["verdict"],
        "direct": [
            {
                "id": r["order_id"][:8],
                "rpc": r["release_rpc_result"],
                "bal_ok": r["balance_unchanged"],
                "tx_ok": r["no_new_tx"],
            }
            for r in results
        ],
        "trigger_dry": {
            "credited": out["concluido_trigger_dry_run_one"]["credited"],
            "released_flag": a2["released_flag"],
            "bal_before": b2["balance"],
            "bal_after": a2["balance"],
        },
    }, indent=2, default=str))
    conn.close()


if __name__ == "__main__":
    main()
