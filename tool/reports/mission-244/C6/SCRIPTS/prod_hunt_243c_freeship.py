# -*- coding: utf-8 -*-
"""Prove free-ship via p_delivery hand modality + multi-line stamp + hold qty."""
from __future__ import annotations

import importlib.util
import json
import uuid
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = Path(__file__).resolve().parents[1] / "PROVAS"
spec = importlib.util.spec_from_file_location("z", ROOT / "tool/run_zip144_2_stripe_e2e_prod.py")
z = importlib.util.module_from_spec(spec)
spec.loader.exec_module(z)
z.load_env()
BASE = z.os.environ["SUPABASE_URL"].rstrip("/")
ANON = z.os.environ["SUPABASE_ANON_KEY"]
SELLER_ID = z.os.environ["PROD_TEST_SELLER_ID"]
BUYER_ID = z.os.environ["PROD_TEST_BUYER_H1132_ID"]


def http(method, path, token=None, body=None):
    headers = {"apikey": ANON, "Content-Type": "application/json"}
    headers["Authorization"] = f"Bearer {token or ANON}"
    return z.http(method, f"{BASE}{path}", headers, body)


def cleanup(cur, conn, aid, oids):
    try:
        if aid:
            cur.execute(
                "update public.commerce_checkout_attempts set status='payment_abandoned' where id=%s::uuid",
                (aid,),
            )
        for oid in oids or []:
            cur.execute(
                "update public.orders set status='cancelado' where id=%s::uuid and status in ('reserva_pendente','aguardando_pagamento')",
                (oid,),
            )
        # release holds
        if aid:
            cur.execute(
                "update public.commerce_checkout_holds set released_at=now() where attempt_id=%s::uuid and released_at is null",
                (aid,),
            )
        conn.commit()
    except Exception as e:
        conn.rollback()
        return str(e)
    return None


def main():
    out = {"at": datetime.now(timezone.utc).isoformat(), "phase": "BLIND_C", "findings": {}}
    buyer = z.auth_password(
        z.os.environ["PROD_TEST_BUYER_H1132_EMAIL"],
        z.os.environ["PROD_TEST_BUYER_H1132_PASSWORD"],
    )
    seller = z.auth_password(
        z.os.environ["PROD_TEST_SELLER_EMAIL"],
        z.os.environ["PROD_TEST_SELLER_PASSWORD"],
    )
    btok, stok = buyer["access_token"], seller["access_token"]
    conn, Cur = z.pg()
    cur = conn.cursor(cursor_factory=Cur)

    # Discover valid shipping methods via quote RPC
    cur.execute(
        """
        select p.id::text, p.price::float8 as price, coalesce(p.quantity,0) as qty
        from public.products p
        where p.seller_id=%s::uuid and coalesce(p.quantity,0)>=1
          and coalesce(p.is_sold,false)=false and coalesce(p.list_on_marketplace,true)=true
          and p.price>=5
        order by p.created_at desc nulls last
        limit 10
        """,
        (SELLER_ID,),
    )
    products = cur.fetchall()
    lines1 = [{"product_id": products[0]["id"], "quantity": 1}] if products else []

    methods = [
        "Envio Transportadora (DPD)",
        "dpd",
        "DPD",
        "shop_to_shop",
        "carrier",
        "transportadora",
        "Envio DPD",
        "Envio para ponto DPD",
    ]
    quote_probe = []
    for m in methods:
        for delivery in [
            {"delivery_point_ref": "PT12345", "shipping_modality": "shop_to_shop"},
            {"delivery_point_ref": "PT12345", "shipping_modality": "hand"},
            {"delivery_point_ref": "PT12345", "dpd_service": "hand"},
            {"shipping_modality": "hand"},
        ]:
            c, b = http(
                "POST",
                "/rest/v1/rpc/batata_commerce_quote_shipping_cents",
                btok,
                {"p_shipping_method": m, "p_lines": lines1, "p_delivery": delivery},
            )
            quote_probe.append(
                {
                    "method": m,
                    "delivery": delivery,
                    "http": c,
                    "cents": b if isinstance(b, int) else b,
                }
            )

    # Classify free-ship bypass: carrier-like method + hand modality → 0 while same method + shop_to_shop → >0
    by_method = {}
    for row in quote_probe:
        by_method.setdefault(row["method"], []).append(row)
    bypass = []
    for m, rows in by_method.items():
        normal = [r for r in rows if (r["delivery"] or {}).get("shipping_modality") == "shop_to_shop"]
        hand = [
            r
            for r in rows
            if (r["delivery"] or {}).get("shipping_modality") == "hand"
            or (r["delivery"] or {}).get("dpd_service") == "hand"
        ]
        for n in normal:
            for h in hand:
                if (
                    isinstance(n["cents"], int)
                    and isinstance(h["cents"], int)
                    and n["cents"] > 0
                    and h["cents"] == 0
                ):
                    bypass.append({"method": m, "normal": n, "hand": h})
    out["findings"]["C243-F-019"] = {
        "title": "Quote free-ship via p_delivery hand/dpd_service=hand under carrier method",
        "probe_sample": quote_probe[:12],
        "bypass": bypass[:6],
        "classification": "FAIL" if bypass else "PASS",
        "severity": "P0" if bypass else None,
    }

    # Begin checkout with bypass if found
    begin_result = None
    if bypass and products:
        bp = bypass[0]
        idem = f"qa243c-{uuid.uuid4()}"
        c, b = http(
            "POST",
            "/rest/v1/rpc/batata_commerce_checkout_begin",
            btok,
            {
                "p_lines": lines1,
                "p_shipping_method": bp["method"],
                "p_payment_rail": "stripe",
                "p_delivery": bp["hand"]["delivery"],
                "p_client_idempotency_key": idem,
            },
        )
        aid = b.get("checkout_attempt_id") if isinstance(b, dict) else None
        shipping_cents = None
        total_cents = None
        oids = []
        if aid:
            cur.execute(
                "select id::text, shipping_cents, total_cents, items_cents, status from public.commerce_checkout_attempts where id=%s::uuid",
                (aid,),
            )
            att = cur.fetchone()
            shipping_cents = (att or {}).get("shipping_cents")
            total_cents = (att or {}).get("total_cents")
            cur.execute(
                "select id::text, shipping_cents_charged, shipping_modality, dpd_service, shipping_method, status from public.orders where checkout_attempt_id=%s::uuid",
                (aid,),
            )
            orows = cur.fetchall()
            oids = [r["id"] for r in orows]
            begin_result = {
                "http": c,
                "body_ok": b.get("ok") if isinstance(b, dict) else None,
                "error": b.get("error") if isinstance(b, dict) else None,
                "attempt": dict(att) if att else None,
                "orders": [dict(r) for r in orows],
            }
            cleanup(cur, conn, aid, oids)
        else:
            begin_result = {"http": c, "body": b}
        free_begin = (
            isinstance(shipping_cents, int)
            and shipping_cents == 0
            and begin_result
            and begin_result.get("body_ok") is True
        )
        out["findings"]["C243-F-020"] = {
            "title": "checkout_begin stores shipping_cents=0 with carrier method + hand modality",
            "bypass_used": bp,
            "begin": begin_result,
            "classification": "FAIL" if free_begin else "PARTIAL",
            "severity": "P0" if free_begin else "P1",
        }
    else:
        out["findings"]["C243-F-020"] = {
            "classification": "BLOCKED" if not bypass else "PASS",
            "why": "no bypass or no product",
        }

    # Multi-line shipping stamp
    if len(products) >= 2:
        lines2 = [
            {"product_id": products[0]["id"], "quantity": 1},
            {"product_id": products[1]["id"], "quantity": 1},
        ]
        # use normal carrier if we know one that quotes >0
        method = bypass[0]["method"] if bypass else "Envio Transportadora (DPD)"
        delivery = {"delivery_point_ref": "PT12345", "shipping_modality": "shop_to_shop"}
        idem = f"qa243c2-{uuid.uuid4()}"
        c, b = http(
            "POST",
            "/rest/v1/rpc/batata_commerce_checkout_begin",
            btok,
            {
                "p_lines": lines2,
                "p_shipping_method": method,
                "p_payment_rail": "stripe",
                "p_delivery": delivery,
                "p_client_idempotency_key": idem,
            },
        )
        aid = b.get("checkout_attempt_id") if isinstance(b, dict) else None
        stamp = None
        if aid:
            cur.execute(
                "select shipping_cents, total_cents from public.commerce_checkout_attempts where id=%s::uuid",
                (aid,),
            )
            att = cur.fetchone()
            cur.execute(
                "select id::text, shipping_cents_charged from public.orders where checkout_attempt_id=%s::uuid",
                (aid,),
            )
            orows = cur.fetchall()
            ships = [int(r["shipping_cents_charged"] or 0) for r in orows]
            att_ship = int((att or {}).get("shipping_cents") or 0)
            overstated = len(ships) >= 2 and att_ship > 0 and sum(ships) == att_ship * len(ships)
            stamp = {
                "attempt_shipping": att_ship,
                "orders": [dict(r) for r in orows],
                "sum_orders": sum(ships),
                "overstated_nx": overstated,
            }
            cleanup(cur, conn, aid, [r["id"] for r in orows])
        out["findings"]["C243-F-021"] = {
            "title": "Multi-line bag stamps full shipping on each order",
            "begin_ok": b.get("ok") if isinstance(b, dict) else None,
            "begin_error": b.get("error") if isinstance(b, dict) else None,
            "stamp": stamp,
            "classification": "FAIL" if stamp and stamp.get("overstated_nx") else (
                "PASS" if stamp and not stamp.get("overstated_nx") else "PARTIAL"
            ),
            "severity": "P2" if stamp and stamp.get("overstated_nx") else None,
        }

    # Seller qty during hold
    if products:
        pid = products[0]["id"]
        cur.execute("select quantity from public.products where id=%s::uuid", (pid,))
        q0 = (cur.fetchone() or {}).get("quantity")
        method = bypass[0]["method"] if bypass else "Envio Transportadora (DPD)"
        delivery = (
            {"delivery_point_ref": "PT12345", "shipping_modality": "shop_to_shop"}
            if not bypass
            else bypass[0]["normal"]["delivery"]
        )
        # Prefer a method that begins OK
        # Try begin with hand method which always works for free ship legitimately
        idem = f"qa243c3-{uuid.uuid4()}"
        c, b = http(
            "POST",
            "/rest/v1/rpc/batata_commerce_checkout_begin",
            btok,
            {
                "p_lines": [{"product_id": pid, "quantity": 1}],
                "p_shipping_method": "hand",
                "p_payment_rail": "stripe",
                "p_delivery": {"shipping_modality": "hand"},
                "p_client_idempotency_key": idem,
            },
        )
        aid = b.get("checkout_attempt_id") if isinstance(b, dict) else None
        hold = None
        if aid:
            cur.execute(
                "select count(*)::int as n from public.commerce_checkout_holds where attempt_id=%s::uuid and released_at is null",
                (aid,),
            )
            hn = (cur.fetchone() or {}).get("n")
            # seller tries to reduce qty
            c2, b2 = http(
                "PATCH",
                f"/rest/v1/products?id=eq.{pid}",
                stok,
                {"quantity": 0},
            )
            cur.execute("select quantity from public.products where id=%s::uuid", (pid,))
            q1 = (cur.fetchone() or {}).get("quantity")
            hold = {
                "holds": hn,
                "qty_before": q0,
                "patch_http": c2,
                "qty_after": q1,
                "mutated": q1 != q0 and int(q1 or 0) == 0,
            }
            # restore qty
            if hold["mutated"]:
                cur.execute(
                    "update public.products set quantity=%s where id=%s::uuid",
                    (q0, pid),
                )
                conn.commit()
            cur.execute(
                "select id::text from public.orders where checkout_attempt_id=%s::uuid",
                (aid,),
            )
            oids = [r["id"] for r in cur.fetchall()]
            cleanup(cur, conn, aid, oids)
        out["findings"]["C243-F-022"] = {
            "title": "Seller UPDATE products.quantity during active commerce hold",
            "begin_ok": b.get("ok") if isinstance(b, dict) else None,
            "hold": hold,
            "classification": "FAIL" if hold and hold.get("mutated") else (
                "PASS" if hold and not hold.get("mutated") else "PARTIAL"
            ),
            "severity": "P1" if hold and hold.get("mutated") else None,
        }

    # Direct quote RPC proof dump
    (OUT / "prod_hunt_243c_freeship.json").write_text(
        json.dumps(out, indent=2, ensure_ascii=False, default=str), encoding="utf-8"
    )
    print(
        json.dumps(
            {k: v.get("classification") for k, v in out["findings"].items()},
            indent=2,
            ensure_ascii=False,
        )
    )
    conn.close()


if __name__ == "__main__":
    main()
