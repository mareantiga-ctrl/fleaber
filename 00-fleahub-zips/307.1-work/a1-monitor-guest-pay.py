#!/usr/bin/env python3
"""A1-307.1: monitor guest order after owner Hosted Pay (TEST)."""
from __future__ import annotations

import json
import sys
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = ROOT / "00-fleahub-zips" / "307.1-work" / "provas"
STAGE = OUT / "A1_GUEST_CHECKOUT_STAGE.json"

SCRIPTS = [
    str(ROOT / "tool/reports/mission-299/A2/_scripts"),
    str(ROOT / "tool/reports/mission-293.2/A2/_scripts"),
]
for p in SCRIPTS:
    if p not in sys.path:
        sys.path.insert(0, p)

from cred_pg import connect, q  # noqa: E402
from lib299 import sk_test, stripe  # noqa: E402

OID = "65a3bde8-222c-4440-b845-6dedffed9686"
CS = "cs_test_a0vY95b72xZvSV5jq9iyrUuL520GVIkMdk4Z5mDrGYoT0n6bGg0xNjpcJS"
PID = "b81db64e-2a8c-4004-be6a-6b9d3690cc11"


def now():
    return datetime.now(timezone.utc).isoformat()


def main():
    stage = json.loads(STAGE.read_text(encoding="utf-8")) if STAGE.exists() else {}
    stock_before = (stage.get("stock_before") or [{}])[0]
    sk = sk_test()
    assert sk.startswith("sk_test_")
    http_st, sess = stripe(sk, "GET", f"checkout/sessions/{CS}")
    c = connect(read_only=True)
    order = q(
        c,
        """
        select id::text, status, buyer_id::text, guest_session_id::text,
               amount_paid_cents, price_total::float8, stock_units_applied,
               stripe_checkout_session_id, stripe_payment_intent_id,
               payment_method, created_at
        from orders where id=%s::uuid
        """,
        (OID,),
    )
    prod = q(
        c,
        """
        select id::text, quantity, coalesce(is_sold,false) as is_sold, price::float8
        from products where id=%s::uuid
        """,
        (PID,),
    )
    attempt = q(
        c,
        """
        select id::text, status, stripe_checkout_session_id, total_cents,
               expires_at::text
        from commerce_checkout_attempts
        where stripe_checkout_session_id=%s
        order by created_at desc limit 3
        """,
        (CS,),
    )
    wallet_tx = []
    try:
        wallet_tx = q(
            c,
            """
            select id::text, type, amount_cents, order_id::text, created_at
            from wallet_transactions
            where order_id=%s::uuid
            order by created_at desc limit 10
            """,
            (OID,),
        )
    except Exception as e:
        wallet_tx = [{"error": str(e)[:200]}]
        c.rollback()
    c.close()

    o = (order or [{}])[0]
    p = (prod or [{}])[0]
    paid = (o.get("status") or "").lower() in ("pago", "enviado", "concluido", "entregue")
    stock_ok = None
    if stock_before:
        qb = int(stock_before.get("quantity") or 0)
        qa = int(p.get("quantity") or 0)
        stock_ok = (qa == qb - 1) or (p.get("is_sold") is True and qa == 0)
    out = {
        "at": now(),
        "order_id": OID,
        "cs": CS,
        "stripe": {
            "http": http_st,
            "status": (sess or {}).get("status"),
            "payment_status": (sess or {}).get("payment_status"),
            "livemode": (sess or {}).get("livemode"),
            "amount_total": (sess or {}).get("amount_total"),
            "payment_intent": (sess or {}).get("payment_intent"),
        },
        "order": order,
        "product": prod,
        "stock_before": stock_before,
        "stock_delta_ok": stock_ok,
        "attempt": attempt,
        "wallet_tx": wallet_tx,
        "paid_like": paid,
    }
    if (sess or {}).get("livemode") is True:
        out["verdict"] = "FAIL_LIVE_REFUSED"
    elif (sess or {}).get("payment_status") == "paid" and paid and o.get("amount_paid_cents") == 328:
        out["verdict"] = "PASS_GUEST_SETTLE" if stock_ok else "PASS_COM_AVISO_STOCK"
    elif (sess or {}).get("payment_status") == "paid" and not paid:
        out["verdict"] = "FAIL_PAID_NO_SETTLE"
    elif (sess or {}).get("status") == "open":
        out["verdict"] = "WAITING_OWNER_PAY"
    else:
        out["verdict"] = f"STATE_stripe={(sess or {}).get('status')}_order={o.get('status')}"

    path = OUT / "A1_GUEST_PAY_MONITOR.json"
    path.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
    print("VERDICT", out["verdict"])
    print("STRIPE", out["stripe"])
    print("ORDER_STATUS", o.get("status"), "cents", o.get("amount_paid_cents"))
    print("STOCK", p)
    print("WROTE", path)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
