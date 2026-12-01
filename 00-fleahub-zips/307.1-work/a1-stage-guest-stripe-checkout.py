#!/usr/bin/env python3
"""A1-307.1 follow-up: stage ONE fresh guest Stripe TEST Hosted Checkout.

NO-GO · Stripe TEST only · no LIVE · no DPD comercial · no secrets in output.
"""
from __future__ import annotations

import json
import sys
import time
import uuid
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = ROOT / "00-fleahub-zips" / "307.1-work" / "provas"
OUT.mkdir(parents=True, exist_ok=True)

SCRIPTS = [
    str(ROOT / "tool/reports/mission-299/A2/_scripts"),
    str(ROOT / "tool/reports/mission-293.2/A2/_scripts"),
]
for p in SCRIPTS:
    if p not in sys.path:
        sys.path.insert(0, p)

from a2lib import edge, jbody, rest, rpc  # noqa: E402
from cred_pg import anon_key, connect, q  # noqa: E402
from lib299 import (  # noqa: E402
    SELLER2,
    attempt_of,
    begin_checkout,
    create_pi,
    cs_of,
    oid_of,
    pay_url_of,
    sk_test,
    stripe,
    url_of,
)

ANON = anon_key()
TAG = f"a1-3071-guest-{uuid.uuid4().hex[:8]}"


def now():
    return datetime.now(timezone.utc).isoformat()


def soft_clear_overlap(c, sk):
    """Expire only open guest/seller2 attempts that would block CPI — narrow scope."""
    open_att = q(
        c,
        """
        select id::text, status, guest_session_id::text, buyer_id::text,
               seller_id::text, stripe_checkout_session_id, expires_at::text
        from commerce_checkout_attempts
        where status in ('drafted','payment_started_valid','payment_processing')
           or expires_at > now()
        order by created_at desc
        limit 40
        """,
    )
    cleared = []
    for a in open_att or []:
        is_guest = a.get("guest_session_id") is not None
        is_seller2 = (a.get("seller_id") or "") == SELLER2
        if not (is_guest or is_seller2):
            continue
        cs = a.get("stripe_checkout_session_id")
        if cs and str(cs).startswith("cs_test_"):
            stripe(sk, "POST", f"checkout/sessions/{cs}/expire", {})
        q(
            c,
            """
            update commerce_checkout_attempts
            set status='timed_out', expires_at=now() - interval '1 second', updated_at=now()
            where id=%s::uuid
              and status in ('drafted','payment_started_valid','payment_processing')
            """,
            (a["id"],),
        )
        cleared.append(a["id"])
    # release holds tied to those attempts only
    if cleared:
        q(
            c,
            """
            update commerce_checkout_holds
            set status='released', released_at=now()
            where released_at is null and consumed_at is null
              and attempt_id = any(%s::uuid[])
            """,
            (cleared,),
        )
        q(
            c,
            """
            update orders set status='cancelado'
            where lower(coalesce(status,'')) in (
                'reserva_pendente','reservado','pendente','aguarda_pagamento',
                'payment_processing','pending','unpaid'
              )
              and created_at > now() - interval '12 hours'
              and (
                guest_session_id is not null
                or seller_id=%s::uuid
              )
              and coalesce(amount_paid_cents,0)=0
              and stripe_payment_intent_id is null
            """,
            (SELLER2,),
        )
    return {"open_before": open_att, "cleared_attempt_ids": cleared}


def pick_product(c):
    rows = q(
        c,
        """
        select id::text, price::float8, quantity, title, seller_id::text
        from products
        where seller_id=%s::uuid
          and coalesce(is_sold,false)=false
          and coalesce(quantity,0)>0
          and coalesce(is_draft,false)=false
          and coalesce(list_on_marketplace,true)=true
          and coalesce(price,0)>0
          and coalesce(price,0) < 30
        order by created_at desc nulls last
        limit 5
        """,
        (SELLER2,),
    )
    return rows


def main():
    out = {
        "at": now(),
        "mission": "307.1",
        "agent": "A1-followup",
        "tag": TAG,
        "mode": "guest_stripe_test",
        "nogo": True,
    }
    sk = sk_test()
    assert sk.startswith("sk_test_"), "REFUSE: not Stripe TEST key"
    out["stripe_mode"] = "test"

    c = connect(read_only=False)
    out["clear"] = soft_clear_overlap(c, sk)
    prods = pick_product(c)
    out["products_candidates"] = prods
    if not prods:
        out["verdict"] = "FAIL_no_product"
        (OUT / "A1_GUEST_CHECKOUT_STAGE.json").write_text(
            json.dumps(out, indent=2, default=str), encoding="utf-8"
        )
        print(json.dumps(out, indent=2, default=str)[:2000])
        c.close()
        return 2
    # stock snapshot before
    pid = prods[0]["id"]
    stock_before = q(
        c,
        """
        select id::text, quantity, coalesce(is_sold,false) as is_sold, price::float8
        from products where id=%s::uuid
        """,
        (pid,),
    )
    out["stock_before"] = stock_before
    c.close()

    time.sleep(0.4)

    r_mint = rpc(
        "batata_commerce_guest_session_create",
        {"p_ttl_seconds": 3600},
        token=ANON,
        use_auth=True,
    )
    mint_body = jbody(r_mint)
    guest_token = mint_body.get("guest_token") if isinstance(mint_body, dict) else None
    out["mint"] = {
        "status": r_mint.get("status"),
        "ok": bool(guest_token),
        "err": (mint_body or {}).get("error") if isinstance(mint_body, dict) else None,
    }
    if not guest_token:
        out["verdict"] = "FAIL_mint"
        out["mint_body"] = mint_body
        (OUT / "A1_GUEST_CHECKOUT_STAGE.json").write_text(
            json.dumps(out, indent=2, default=str), encoding="utf-8"
        )
        print(json.dumps(out, indent=2, default=str)[:2500])
        return 3

    st, bp, key = begin_checkout(
        ANON, pid, shipping="hand", tag=TAG, guest_token=guest_token
    )
    oid = oid_of(bp)
    attempt = attempt_of(bp)
    out["begin"] = {
        "status": st,
        "oid": oid,
        "attempt": attempt,
        "idem_key": key,
        "ok": (bp or {}).get("ok") if isinstance(bp, dict) else None,
        "err": (bp or {}).get("error") if isinstance(bp, dict) else None,
        "total_cents": (bp or {}).get("total_cents") if isinstance(bp, dict) else None,
        "items_cents": (bp or {}).get("items_cents") if isinstance(bp, dict) else None,
    }
    if not oid or not attempt:
        out["verdict"] = "FAIL_begin"
        out["begin_body"] = bp
        (OUT / "A1_GUEST_CHECKOUT_STAGE.json").write_text(
            json.dumps(out, indent=2, default=str), encoding="utf-8"
        )
        print(json.dumps(out, indent=2, default=str)[:3000])
        return 4

    pi_st, pi_body = create_pi(
        ANON, oid, attempt, pid, seller_id=SELLER2, buyer_id=None, guest_token=guest_token
    )
    pay_url = pay_url_of(pi_body if isinstance(pi_body, dict) else {}, oid)
    cs = cs_of(pi_body) if isinstance(pi_body, dict) else None
    direct_url = url_of(pi_body) if isinstance(pi_body, dict) else None

    # Fallback: if CPI returned overlapping but CS exists on attempt, recover URL
    if (not pay_url or pi_st not in (200, 201)) and attempt:
        c = connect(read_only=True)
        att_row = q(
            c,
            """
            select id::text, status, stripe_checkout_session_id, total_cents
            from commerce_checkout_attempts where id=%s::uuid
            """,
            (attempt,),
        )
        c.close()
        out["attempt_after_pi"] = att_row
        cs2 = (att_row or [{}])[0].get("stripe_checkout_session_id") if att_row else None
        if cs2 and str(cs2).startswith("cs_test_"):
            http_st, sess = stripe(sk, "GET", f"checkout/sessions/{cs2}")
            out["stripe_recover"] = {
                "http": http_st,
                "status": (sess or {}).get("status"),
                "payment_status": (sess or {}).get("payment_status"),
                "url": (sess or {}).get("url"),
                "amount_total": (sess or {}).get("amount_total"),
            }
            if (sess or {}).get("status") == "open" and (sess or {}).get("url"):
                cs = cs2
                direct_url = sess["url"]
                pay_url = f"https://fleaber.pt/g/pay/?cs={cs}&oid={oid}"
                pi_st = 200

    amt_cents = None
    if isinstance(pi_body, dict):
        amt_cents = (
            pi_body.get("amount_total")
            or pi_body.get("total_cents")
            or pi_body.get("amount")
        )
    if amt_cents is None and out.get("begin", {}).get("total_cents"):
        amt_cents = out["begin"]["total_cents"]
    if amt_cents is None and out.get("stripe_recover", {}).get("amount_total"):
        amt_cents = out["stripe_recover"]["amount_total"]
    if amt_cents is None:
        amt_cents = int(round(float(prods[0]["price"]) * 100))

    amt_eur = round(float(amt_cents) / 100.0, 2)

    out["pi"] = {
        "status": pi_st,
        "cs": cs,
        "direct_url": direct_url,
        "pay_url": pay_url,
        "err": (pi_body.get("error") if isinstance(pi_body, dict) else None),
        "keys": list(pi_body.keys())[:25] if isinstance(pi_body, dict) else None,
    }
    out["amount_cents"] = int(amt_cents)
    out["amount_eur"] = amt_eur
    out["order_id"] = oid
    out["product_id"] = pid
    out["instruction_pt"] = (
        "Abre o link em Chrome anónimo, cartão TEST 4242…, e carrega em Pagar."
    )

    # Prefer Stripe direct Hosted URL when available (owner presses Pay there)
    preferred = direct_url if (direct_url and str(direct_url).startswith("https://checkout.stripe.com")) else pay_url
    out["checkout_url"] = preferred

    if pi_st in (200, 201) and preferred and cs and str(cs).startswith("cs_test_"):
        # verify session still open
        http_st, sess = stripe(sk, "GET", f"checkout/sessions/{cs}")
        out["stripe_verify"] = {
            "http": http_st,
            "status": (sess or {}).get("status"),
            "payment_status": (sess or {}).get("payment_status"),
            "livemode": (sess or {}).get("livemode"),
            "amount_total": (sess or {}).get("amount_total"),
            "url": (sess or {}).get("url"),
        }
        if (sess or {}).get("livemode") is True:
            out["verdict"] = "FAIL_LIVE_REFUSED"
        elif (sess or {}).get("status") == "open":
            if (sess or {}).get("url"):
                out["checkout_url"] = sess["url"]
            if (sess or {}).get("amount_total"):
                out["amount_cents"] = sess["amount_total"]
                out["amount_eur"] = round(sess["amount_total"] / 100.0, 2)
            out["verdict"] = "READY_OWNER_PAY"
        else:
            out["verdict"] = f"FAIL_CS_{(sess or {}).get('status')}"
    else:
        out["verdict"] = f"FAIL_PI_{pi_st}"
        out["pi_body_snip"] = (
            {k: pi_body.get(k) for k in list(pi_body)[:30]}
            if isinstance(pi_body, dict)
            else pi_body
        )

    path = OUT / "A1_GUEST_CHECKOUT_STAGE.json"
    path.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")

    # Commander one-liner file (no secrets)
    md = OUT / "A1_GUEST_OWNER_PAY.md"
    md.write_text(
        "\n".join(
            [
                "# A1 307.1 — Guest Stripe TEST Hosted Checkout (fresh)",
                "",
                f"- **When:** {out['at']} (UTC)",
                f"- **Verdict:** {out.get('verdict')}",
                f"- **Order:** `{oid}`",
                f"- **CS:** `{cs}`",
                f"- **Amount:** **{out.get('amount_eur')} EUR** (TEST)",
                f"- **Checkout URL:**",
                f"  {out.get('checkout_url')}",
                f"- **Also /g/pay:** {pay_url}",
                "",
                "## Instrução PT (1 linha)",
                "",
                out["instruction_pt"],
                "",
                "Cartão TEST: `4242 4242 4242 4242` · qualquer data futura · CVC qualquer.",
                "Quando pagares: responde `GUEST-PAY: PASS` + valor + se viste encomenda `pago`.",
                "",
                "NO-GO · Stripe TEST only · sem LIVE.",
                "",
            ]
        ),
        encoding="utf-8",
    )

    print("VERDICT", out.get("verdict"))
    print("ORDER", oid)
    print("CS", cs)
    print("AMOUNT_EUR", out.get("amount_eur"))
    print("URL", out.get("checkout_url"))
    print("WROTE", path)
    print("WROTE", md)
    return 0 if out.get("verdict") == "READY_OWNER_PAY" else 1


if __name__ == "__main__":
    raise SystemExit(main())
