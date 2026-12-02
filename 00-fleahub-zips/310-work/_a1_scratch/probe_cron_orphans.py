#!/usr/bin/env python3
"""Probe the 3 A2 hand-cron entregue orphans for wallet-release risk (PROD RO)."""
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
ALSO = [
    "48fbe3f2-af0d-457f-ab11-8ee1584d1c0a",  # refund hole — not entregue but watch
]


def load():
    spec = importlib.util.spec_from_file_location("c", CRED)
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


def red(s):
    if not s:
        return s
    s = str(s)
    return s[:8] + "…" + s[-4:] if len(s) > 12 else s[:4] + "…"


def main():
    m = load()
    conn = m.connect(read_only=True)
    ids = ORPHANS + ALSO
    orders = m.q(
        conn,
        """
        SELECT id::text, status, price_total, amount_paid_cents,
               stripe_payment_intent_id, stripe_checkout_session_id,
               stripe_refund_id, stripe_refunded_at,
               ops_stripe_mode, ops_dpd_mode, shipping_method, shipping_modality,
               shipped_at, created_at, dpd_delivered_at, dpd_phase,
               wallet_release_processed_at, wallet_refund_processed_at,
               seller_id::text, buyer_id::text,
               payment_method
        FROM public.orders
        WHERE id = ANY(%s::uuid[])
        ORDER BY created_at
        """,
        (ids,),
    )
    for o in orders:
        for k in (
            "stripe_payment_intent_id",
            "stripe_checkout_session_id",
            "stripe_refund_id",
        ):
            if o.get(k):
                o[k + "_prefix"] = str(o[k])[:12]
                o[k] = red(o[k])

    # Would release pass filters if status became concluido?
    fn = m.q(
        conn,
        """
        SELECT md5(prosrc) AS md5,
               position('pi_test_2801_' in prosrc) > 0 AS rejects_synth,
               position('stripe_refund_id' in prosrc) > 0 AS checks_refund,
               position('concluido' in prosrc) > 0 AS needs_concluido,
               position('amount_paid_cents' in prosrc) > 0 AS needs_cents
        FROM pg_proc WHERE proname = 'batata_release_seller_wallet_for_order'
        """,
    )[0]

    release_src = m.q(
        conn,
        "SELECT prosrc FROM pg_proc WHERE proname = 'batata_release_seller_wallet_for_order'",
    )[0]["prosrc"]

    assessments = []
    for o in orders:
        reasons_block = []
        reasons_pass = []
        if o["status"] != "concluido":
            reasons_block.append(f"status_now={o['status']} (cron may set concluido)")
        if o.get("stripe_refund_id"):
            reasons_block.append("has_stripe_refund_id")
        else:
            reasons_pass.append("no_stripe_refund_id_in_db")
        cents = o.get("amount_paid_cents")
        pi = o.get("stripe_payment_intent_id") or ""
        # use prefix fields after redaction — re-query raw markers
        assessments.append(
            {
                "id": o["id"],
                "status": o["status"],
                "price_total": o["price_total"],
                "amount_paid_cents": cents,
                "ops_stripe_mode": o["ops_stripe_mode"],
                "has_refund_id": bool(o.get("stripe_refund_id")),
                "wallet_release_processed_at": o.get("wallet_release_processed_at"),
                "note_block": reasons_block,
                "note_pass": reasons_pass,
            }
        )

    # Raw authority fields for orphans only
    raw = m.q(
        conn,
        """
        SELECT id::text,
               amount_paid_cents,
               (stripe_payment_intent_id IS NOT NULL) AS has_pi,
               left(coalesce(stripe_payment_intent_id,''), 12) AS pi_prefix,
               (stripe_payment_intent_id ~ %s) AS pi_shape_ok,
               (stripe_payment_intent_id LIKE %s) AS synth_pi,
               (stripe_checkout_session_id IS NOT NULL) AS has_session,
               left(coalesce(stripe_checkout_session_id,''), 12) AS cs_prefix,
               (stripe_refund_id IS NOT NULL) AS has_refund,
               payment_method,
               ops_stripe_mode,
               status,
               price_total,
               seller_id::text,
               wallet_release_processed_at IS NOT NULL AS release_done
        FROM public.orders WHERE id = ANY(%s::uuid[])
        """,
        (r"^pi_[A-Za-z0-9]+$", "pi_test_2801_%", ORPHANS),
    )

    # seller wallet risk for those sellers
    seller_ids = list({r["seller_id"] for r in raw})
    wallets = []
    if seller_ids:
        wallets = m.q(
            conn,
            """
            SELECT id::text, balance::text, held_balance::text, risk_status, risk_hold_reason
            FROM public.wallets WHERE id = ANY(%s::uuid[])
            """,
            (seller_ids,),
        )

    # Does auto-conclude call release?
    cron_src = m.q(
        conn,
        "SELECT prosrc FROM pg_proc WHERE proname = 'batata_auto_conclude_delivery_cron'",
    )[0]["prosrc"]
    cron_calls_release = "batata_release_seller_wallet_for_order" in cron_src
    cron_calls_credit = "batata_credit_wallet" in cron_src

    # tx counts for orphans
    txs = m.q(
        conn,
        """
        SELECT order_id::text, count(*)::int AS n, coalesce(sum(amount),0)::text AS sum_amt
        FROM public.wallet_transactions
        WHERE order_id = ANY(%s::uuid[])
        GROUP BY order_id
        """,
        (ORPHANS,),
    )

    # webhook refund trails for orphans
    refund_ev = m.q(
        conn,
        """
        SELECT order_id::text, stripe_event_id, event_type, process_status, received_at
        FROM public.stripe_webhook_events
        WHERE order_id = ANY(%s::uuid[])
          AND event_type ILIKE %s
        ORDER BY received_at
        """,
        (ORPHANS, "%refund%"),
    )

    out = {
        "probed_at_utc": datetime.now(timezone.utc).isoformat(),
        "project": "bpmpkzwnrbmuqnhgdscf",
        "a2_orphan_ids": ORPHANS,
        "orders": orders,
        "orphan_authority_raw": raw,
        "seller_wallets": wallets,
        "wallet_tx_by_order": txs,
        "refund_events": refund_ev,
        "release_fn": fn,
        "cron_calls_release": cron_calls_release,
        "cron_calls_credit": cron_calls_credit,
        "release_gate_snippet_has_refund_check": "stripe_refund_id" in release_src,
        "watchlist_note": (
            "Next */15 cron will set these 3 entregue→concluido; "
            "if cron invokes release, credits may fire when authority filters pass."
        ),
    }
    OUT.mkdir(parents=True, exist_ok=True)
    path = OUT / "A1_310_CRON_ORPHAN_RELEASE_WATCH.json"
    path.write_text(json.dumps(out, indent=2, default=str, ensure_ascii=False), encoding="utf-8")
    t = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-310\A1\provas")
    t.mkdir(parents=True, exist_ok=True)
    (t / path.name).write_text(path.read_text(encoding="utf-8"), encoding="utf-8")
    print("wrote", path.name)
    print(json.dumps({
        "cron_calls_release": cron_calls_release,
        "orphans": [
            {
                "id": r["id"][:8],
                "status": r["status"],
                "cents": r["amount_paid_cents"],
                "pi_shape_ok": r["pi_shape_ok"],
                "synth": r["synth_pi"],
                "has_session": r["has_session"],
                "has_refund": r["has_refund"],
                "mode": r["ops_stripe_mode"],
                "price": r["price_total"],
            }
            for r in raw
        ],
        "wallets": wallets,
    }, indent=2, default=str))
    conn.close()


if __name__ == "__main__":
    main()
