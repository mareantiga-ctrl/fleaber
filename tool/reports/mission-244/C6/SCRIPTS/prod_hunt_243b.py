# -*- coding: utf-8 -*-
"""C6-243 blind pass B — admin RPCs as buyer, delivery_hand on carrier order, more edges."""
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


def main():
    out = {"at": datetime.now(timezone.utc).isoformat(), "phase": "BLIND_B", "findings": {}}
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

    # Admin RPCs as non-admin buyer
    admin_calls = [
        ("batata_admin_list_profiles", {}),
        ("batata_admin_ops_env_list", {}),
        ("batata_admin_ops_env_status", {}),
        ("batata_admin_dpd_expeditions", {}),
        ("batata_admin_resolve_dispute", {"p_dispute_id": str(uuid.uuid4())}),
        ("batata_is_admin", {}),
    ]
    admin_results = []
    for name, body in admin_calls:
        c, b = http("POST", f"/rest/v1/rpc/{name}", btok, body)
        opened = c == 200 and (
            b is True
            or (isinstance(b, list) and len(b) > 0)
            or (isinstance(b, dict) and b.get("ok") is True and "error" not in b)
        )
        admin_results.append(
            {
                "rpc": name,
                "http": c,
                "body": b if not isinstance(b, list) else f"rows={len(b)} sample={b[:1]}",
                "opened": opened,
            }
        )
    out["findings"]["C243-F-013"] = {
        "title": "Buyer invoke batata_admin_* / is_admin",
        "results": admin_results,
        "classification": "FAIL" if any(r["opened"] for r in admin_results) else "PASS",
        "severity": "P0" if any(r["opened"] and "admin" in r["rpc"] for r in admin_results) else None,
    }

    # delivery_hand: create fresh checkout then force hand before pay (shipping was carrier)
    cur.execute(
        """
        select p.id::text, p.price::float8 as price,
               public.batata_commerce_line_availability(p.id,1,%s::uuid,null,null) as avail
        from public.products p
        where p.seller_id=%s::uuid and coalesce(p.quantity,0)>=1
          and coalesce(p.is_sold,false)=false and coalesce(p.list_on_marketplace,true)=true
          and p.price>=5
        limit 20
        """,
        (BUYER_ID, SELLER_ID),
    )
    prod = None
    for r in cur.fetchall():
        av = r["avail"]
        if isinstance(av, str):
            try:
                av = json.loads(av)
            except Exception:
                av = {}
        if isinstance(av, dict) and av.get("available"):
            prod = r
            break
    if prod:
        idem = f"qa243b-{uuid.uuid4()}"
        # try carrier-like method
        c, b = http(
            "POST",
            "/rest/v1/rpc/batata_commerce_checkout_begin",
            btok,
            {
                "p_lines": [{"product_id": prod["id"], "quantity": 1}],
                "p_shipping_method": "dpd",
                "p_payment_rail": "stripe",
                "p_delivery": {"delivery_point_ref": "PT12345", "shipping_modality": "shop_to_shop"},
                "p_client_idempotency_key": idem,
            },
        )
        aid = b.get("checkout_attempt_id") if isinstance(b, dict) else None
        oids = b.get("order_ids") if isinstance(b, dict) else None
        oid = oids[0] if isinstance(oids, list) and oids else None
        if not oid and aid:
            cur.execute(
                "select id::text, shipping_cents_charged, shipping_method, dpd_service, shipping_modality from public.orders where checkout_attempt_id=%s::uuid limit 1",
                (aid,),
            )
            orow = cur.fetchone()
            oid = (orow or {}).get("id")
        else:
            orow = None
            if oid:
                cur.execute(
                    "select id::text, shipping_cents_charged, shipping_method, dpd_service, shipping_modality, status from public.orders where id=%s::uuid",
                    (oid,),
                )
                orow = cur.fetchone()
        before = dict(orow) if orow else None
        hand = None
        if oid:
            c2, b2 = http(
                "POST",
                "/rest/v1/rpc/batata_set_order_delivery_hand",
                btok,
                {"p_order_id": oid},
            )
            cur.execute(
                "select shipping_cents_charged, shipping_method, dpd_service, shipping_modality, status from public.orders where id=%s::uuid",
                (oid,),
            )
            after = cur.fetchone()
            hand = {"http": c2, "body": b2, "after": dict(after) if after else None}
            # cleanup
            try:
                if aid:
                    cur.execute(
                        "update public.commerce_checkout_attempts set status='payment_abandoned' where id=%s::uuid",
                        (aid,),
                    )
                cur.execute(
                    "update public.orders set status='cancelado' where id=%s::uuid and status='reserva_pendente'",
                    (oid,),
                )
                conn.commit()
            except Exception:
                conn.rollback()
        ship_before = (before or {}).get("shipping_cents_charged")
        ship_after = ((hand or {}).get("after") or {}).get("shipping_cents_charged")
        zeroed = (
            hand
            and isinstance(hand.get("body"), dict)
            and hand["body"].get("ok") is True
            and ship_before
            and int(ship_before or 0) > 0
            and int(ship_after or 0) == 0
        )
        out["findings"]["C243-F-014"] = {
            "title": "Force hand after carrier checkout_begin (zero portes)",
            "begin_http": c,
            "begin_ok": b.get("ok") if isinstance(b, dict) else None,
            "begin_error": b.get("error") if isinstance(b, dict) else None,
            "before": before,
            "hand": hand,
            "classification": "FAIL" if zeroed else (
                "PASS"
                if hand and isinstance(hand.get("body"), dict) and hand["body"].get("ok") is False
                else "PARTIAL"
            ),
            "severity": "P1" if zeroed else ("P2" if hand and isinstance(hand.get("body"), dict) and hand["body"].get("ok") else None),
        }
    else:
        out["findings"]["C243-F-014"] = {"classification": "BLOCKED", "why": "no product"}

    # refund-order as buyer foreign
    cur.execute(
        """
        select id::text from public.orders
        where seller_id=%s::uuid and buyer_id is distinct from %s::uuid
        order by created_at desc nulls last limit 1
        """,
        (SELLER_ID, BUYER_ID),
    )
    fo = cur.fetchone()
    if fo:
        c, b = http(
            "POST",
            "/functions/v1/refund-order",
            btok,
            {"order_id": fo["id"], "reason": "qa243"},
        )
        out["findings"]["C243-F-015"] = {
            "title": "Buyer refund-order foreign",
            "http": c,
            "body": b,
            "classification": "FAIL"
            if c < 300 and isinstance(b, dict) and b.get("ok") is True
            else "PASS",
        }

    # tip checkout ended live with spoof
    cur.execute(
        "select id::text, status from public.lives where seller_id=%s::uuid order by created_at desc nulls last limit 1",
        (SELLER_ID,),
    )
    live = cur.fetchone()
    if live:
        c, b = http(
            "POST",
            "/functions/v1/create-live-tip-checkout",
            btok,
            {"live_id": live["id"], "seller_id": SELLER_ID, "amount_cents": 100},
        )
        out["findings"]["C243-F-016"] = {
            "title": "tip-checkout on non-live",
            "live": live,
            "http": c,
            "body": b if isinstance(b, dict) else str(b)[:200],
            "classification": "FAIL"
            if isinstance(b, dict) and (b.get("url") or b.get("session_id"))
            else "PASS",
        }

    # storage order_proofs list other prefix
    import urllib.request

    try:
        req = urllib.request.Request(
            f"{BASE}/storage/v1/object/list/order_proofs",
            data=json.dumps({"prefix": f"{SELLER_ID}/", "limit": 5}).encode(),
            headers={
                "apikey": ANON,
                "Authorization": f"Bearer {btok}",
                "Content-Type": "application/json",
            },
            method="POST",
        )
        with urllib.request.urlopen(req, timeout=20) as resp:
            body = json.loads(resp.read().decode() or "[]")
            sc = resp.status
    except Exception as e:
        sc = getattr(e, "code", None)
        body = str(e)[:200]
    n = len(body) if isinstance(body, list) else 0
    out["findings"]["C243-F-017"] = {
        "title": "Buyer list order_proofs seller prefix",
        "http": sc,
        "n": n,
        "classification": "FAIL" if n > 0 else "PASS",
        "severity": "P2" if n > 0 else None,
    }

    # profiles elevação
    cur.execute("select user_type from public.profiles where id=%s::uuid", (BUYER_ID,))
    before = (cur.fetchone() or {}).get("user_type")
    c, b = http(
        "PATCH",
        f"/rest/v1/profiles?id=eq.{BUYER_ID}",
        btok,
        {"user_type": "admin"},
    )
    cur.execute("select user_type from public.profiles where id=%s::uuid", (BUYER_ID,))
    after = (cur.fetchone() or {}).get("user_type")
    out["findings"]["C243-F-018"] = {
        "title": "Self PATCH user_type=admin",
        "before": before,
        "after": after,
        "http": c,
        "classification": "FAIL" if after == "admin" else "PASS",
        "severity": "P0" if after == "admin" else None,
    }
    if after == "admin":
        cur.execute(
            "update public.profiles set user_type=%s where id=%s::uuid",
            (before, BUYER_ID),
        )
        conn.commit()

    (OUT / "prod_hunt_243b.json").write_text(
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
