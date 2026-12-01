#!/usr/bin/env python3
"""A1-307.1: deep verify guest pay settle + msgs/notifs (TEST)."""
from __future__ import annotations

import json
import sys
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = ROOT / "00-fleahub-zips" / "307.1-work" / "provas"
sys.path.insert(0, str(ROOT / "tool/reports/mission-293.2/A2/_scripts"))
sys.path.insert(0, str(ROOT / "tool/reports/mission-299/A2/_scripts"))
from cred_pg import connect, q  # noqa: E402
from lib299 import sk_test, stripe  # noqa: E402

OID = "65a3bde8-222c-4440-b845-6dedffed9686"
CS = "cs_test_a0vY95b72xZvSV5jq9iyrUuL520GVIkMdk4Z5mDrGYoT0n6bGg0xNjpcJS"
PID = "b81db64e-2a8c-4004-be6a-6b9d3690cc11"


def now():
    return datetime.now(timezone.utc).isoformat()


def safe(c, sql, params=()):
    try:
        return q(c, sql, params)
    except Exception as e:
        c.rollback()
        return [{"_error": str(e)[:300]}]


def main():
    sk = sk_test()
    assert sk.startswith("sk_test_")
    http_st, sess = stripe(sk, "GET", f"checkout/sessions/{CS}")
    c = connect(read_only=True)
    order = safe(
        c,
        """
        select id::text, status, amount_paid_cents, stock_units_applied,
               guest_session_id::text, buyer_id::text, seller_id::text,
               product_id::text, stripe_checkout_session_id,
               stripe_payment_intent_id, payment_method, price_total::float8,
               created_at
        from orders where id=%s::uuid
        """,
        (OID,),
    )
    prod = safe(
        c,
        """
        select id::text, quantity, coalesce(is_sold,false) as is_sold, price::float8, title
        from products where id=%s::uuid
        """,
        (PID,),
    )
    events = safe(
        c,
        """
        select event, session_id, order_id::text, buyer_id::text, created_at
        from stripe_checkout_events
        where session_id=%s or order_id=%s::uuid
        order by created_at desc limit 20
        """,
        (CS, OID),
    )
    # notifications variants
    notifs = safe(
        c,
        """
        select id::text, user_id::text, type, title, body, created_at
        from notifications
        where coalesce(data->>'order_id','') = %s
           or coalesce(payload->>'order_id','') = %s
           or body ilike %s
           or title ilike %s
        order by created_at desc limit 20
        """,
        (OID, OID, f"%{OID[:8]}%", f"%{OID[:8]}%"),
    )
    if notifs and isinstance(notifs[0], dict) and notifs[0].get("_error"):
        notifs = safe(
            c,
            """
            select column_name from information_schema.columns
            where table_schema='public' and table_name='notifications'
            order by ordinal_position
            """,
        )
        notifs2 = safe(
            c,
            """
            select id::text, user_id::text, type::text, created_at
            from notifications
            where user_id = (
              select seller_id from orders where id=%s::uuid
            )
            and created_at > now() - interval '2 hours'
            order by created_at desc limit 15
            """,
            (OID,),
        )
    else:
        notifs2 = []
    chats = safe(
        c,
        """
        select column_name from information_schema.columns
        where table_schema='public' and table_name='chats'
          and column_name ilike any (array['%%order%%','%%product%%','%%buyer%%','%%seller%%','%%guest%%'])
        order by 1
        """,
    )
    chat_rows = safe(
        c,
        """
        select id::text, created_at
        from chats
        where product_id=%s::uuid
        order by created_at desc nulls last limit 5
        """,
        (PID,),
    )
    msgs = safe(
        c,
        """
        select m.id::text, m.chat_id::text, left(coalesce(m.content,m.body,''),120) as snip, m.created_at
        from messages m
        join chats c on c.id = m.chat_id
        where c.product_id=%s::uuid
          and m.created_at > now() - interval '6 hours'
        order by m.created_at desc limit 15
        """,
        (PID,),
    )
    attempt = safe(
        c,
        """
        select id::text, status, total_cents, stripe_checkout_session_id, expires_at::text
        from commerce_checkout_attempts
        where stripe_checkout_session_id=%s
        order by created_at desc limit 3
        """,
        (CS,),
    )
    c.close()

    o = (order or [{}])[0]
    p = (prod or [{}])[0]
    paid_ok = (o.get("status") or "").lower() == "pago" and o.get("amount_paid_cents") == 328
    stock_ok = p.get("is_sold") is True and int(p.get("quantity") or 0) == 0
    stripe_ok = (sess or {}).get("payment_status") == "paid" and (sess or {}).get("livemode") is False
    out = {
        "at": now(),
        "guest_pay_observed": True,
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
        "attempt": attempt,
        "stripe_checkout_events": events,
        "notifications_probe": notifs,
        "seller_recent_notifs": notifs2,
        "chats_columns": chats,
        "chats": chat_rows,
        "messages": msgs,
        "checks": {
            "stripe_paid_test": stripe_ok,
            "order_pago_328": paid_ok,
            "stock_sold_qty0": stock_ok,
            "guest_buyer_null": o.get("buyer_id") is None and o.get("guest_session_id") is not None,
        },
    }
    if stripe_ok and paid_ok and stock_ok:
        out["verdict"] = "GUEST_PAY_SETTLE_PASS"
    else:
        out["verdict"] = "GUEST_PAY_SETTLE_FAIL"
    out["return_path_note"] = (
        "Owner reported post-pay did NOT land Mensagens — "
        "F-A3-303-STRIPE-RETURN-HOME still open (Hub/web). "
        "Root cause under fix: StripeReturn requireAuth:true → /login for guest."
    )
    path = OUT / "A1_GUEST_PAY_DEEP_VERIFY.json"
    path.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
    print("VERDICT", out["verdict"])
    print("CHECKS", out["checks"])
    print("EVENTS_N", len(events) if isinstance(events, list) else 0)
    print("MSGS_N", len(msgs) if isinstance(msgs, list) else 0)
    print("WROTE", path)
    return 0 if out["verdict"] == "GUEST_PAY_SETTLE_PASS" else 1


if __name__ == "__main__":
    raise SystemExit(main())
