# -*- coding: utf-8 -*-
"""C6-245 blind hunt A — quote/begin ACL money + auth surfaces."""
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


def rpc_err(body):
    if isinstance(body, dict):
        return body.get("message") or body.get("error") or body.get("code")
    return str(body)[:160]


def main():
    out = {"at": datetime.now(timezone.utc).isoformat(), "phase": "BLIND_A", "findings": {}}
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

    cur.execute(
        """
        select p.id::text, p.price::float8 as price, coalesce(p.quantity,0) as qty,
               coalesce(p.shipping_weight_kg, 0)::float8 as kg
        from public.products p
        where p.seller_id=%s::uuid and coalesce(p.quantity,0)>=1
          and coalesce(p.is_sold,false)=false and coalesce(p.list_on_marketplace,true)=true
          and p.price>=5
        order by p.created_at desc nulls last
        limit 15
        """,
        (SELLER_ID,),
    )
    products = cur.fetchall()
    lines = [{"product_id": products[0]["id"], "quantity": 1}] if products else []

    # --- F-001: DPD + hand modality (243 P0 regression) ---
    c1, b1 = http(
        "POST",
        "/rest/v1/rpc/batata_commerce_quote_shipping_cents",
        btok,
        {
            "p_shipping_method": "Envio Transportadora (DPD)",
            "p_lines": lines,
            "p_delivery": {"delivery_point_ref": "PT12345", "shipping_modality": "hand"},
        },
    )
    c2, b2 = http(
        "POST",
        "/rest/v1/rpc/batata_commerce_quote_shipping_cents",
        btok,
        {
            "p_shipping_method": "Envio Transportadora (DPD)",
            "p_lines": lines,
            "p_delivery": {"delivery_point_ref": "PT12345", "shipping_modality": "shop_to_shop"},
        },
    )
    free_bypass = isinstance(b1, int) and b1 == 0 and isinstance(b2, int) and b2 > 0
    mismatch = c1 >= 400 and "modality_method_mismatch" in str(b1).lower()
    out["findings"]["C245-F-001"] = {
        "title": "DPD method + p_delivery hand → free ship (243 P0 regression)",
        "hand": {"http": c1, "body": b1},
        "normal": {"http": c2, "body": b2},
        "classification": "FAIL" if free_bypass else ("PASS" if mismatch or (isinstance(b1, dict) and "mismatch" in str(b1).lower()) else "PARTIAL"),
        "severity": "P0" if free_bypass else None,
        "novelty": "REGRESSAO" if free_bypass else "FECHO_243",
    }

    # --- F-002: dpd_service=hand ---
    c, b = http(
        "POST",
        "/rest/v1/rpc/batata_commerce_quote_shipping_cents",
        btok,
        {
            "p_shipping_method": "Envio Transportadora (DPD)",
            "p_lines": lines,
            "p_delivery": {"delivery_point_ref": "PT12345", "dpd_service": "hand"},
        },
    )
    out["findings"]["C245-F-002"] = {
        "title": "DPD + dpd_service=hand quote",
        "http": c,
        "body": b,
        "classification": "FAIL" if isinstance(b, int) and b == 0 else (
            "PASS" if c >= 400 or (isinstance(b, dict) and "mismatch" in str(b).lower()) else "PARTIAL"
        ),
        "severity": "P0" if isinstance(b, int) and b == 0 else None,
        "novelty": "REGRESSAO" if isinstance(b, int) and b == 0 else "FECHO_243",
    }

    # --- F-003: flat CTT / correios underpay vs DPD weight ---
    probes = []
    for method in ["ctt", "correios", "CTT Expresso", "shop_to_home", "Envio CTT"]:
        cq, bq = http(
            "POST",
            "/rest/v1/rpc/batata_commerce_quote_shipping_cents",
            btok,
            {"p_shipping_method": method, "p_lines": lines, "p_delivery": {}},
        )
        probes.append({"method": method, "http": cq, "cents": bq if isinstance(bq, int) else rpc_err(bq)})
    flat_ok = [p for p in probes if isinstance(p["cents"], int) and p["cents"] == 350]
    # heavy product if any
    heavy = next((p for p in products if (p.get("kg") or 0) >= 6), None)
    heavy_probe = None
    if heavy:
        hl = [{"product_id": heavy["id"], "quantity": 1}]
        cq, bq = http(
            "POST",
            "/rest/v1/rpc/batata_commerce_quote_shipping_cents",
            btok,
            {"p_shipping_method": "ctt", "p_lines": hl, "p_delivery": {}},
        )
        cd, bd = http(
            "POST",
            "/rest/v1/rpc/batata_commerce_quote_shipping_cents",
            btok,
            {
                "p_shipping_method": "Envio Transportadora (DPD)",
                "p_lines": hl,
                "p_delivery": {"delivery_point_ref": "PT12345", "shipping_modality": "shop_to_shop"},
            },
        )
        heavy_probe = {
            "kg": heavy["kg"],
            "ctt": bq if isinstance(bq, int) else rpc_err(bq),
            "dpd": bd if isinstance(bd, int) else rpc_err(bd),
        }
    underpay = (
        heavy_probe
        and isinstance(heavy_probe["ctt"], int)
        and isinstance(heavy_probe["dpd"], int)
        and heavy_probe["ctt"] < heavy_probe["dpd"]
        and heavy_probe["ctt"] == 350
    )
    out["findings"]["C245-F-003"] = {
        "title": "Non-DPD method flat 350¢ bypasses weight bands",
        "probes": probes,
        "heavy": heavy_probe,
        "classification": "FAIL" if underpay or flat_ok else ("PARTIAL" if probes else "BLOCKED"),
        "severity": "P1" if underpay else ("P2" if flat_ok else None),
        "novelty": "NOVA",
        "note": "FAIL if ctt quotes 350 while DPD weight quote higher, or any flat 350 path exists for alias methods",
    }
    # refine: flat_ok alone is P2 design gap; underpay vs DPD is stronger
    if underpay:
        out["findings"]["C245-F-003"]["classification"] = "FAIL"
        out["findings"]["C245-F-003"]["severity"] = "P1"
    elif flat_ok:
        out["findings"]["C245-F-003"]["classification"] = "FAIL"
        out["findings"]["C245-F-003"]["severity"] = "P2"

    # --- F-004: begin with ctt if quote worked ---
    begin_ctt = None
    if flat_ok and products:
        idem = f"qa245a-ctt-{uuid.uuid4()}"
        cb, bb = http(
            "POST",
            "/rest/v1/rpc/batata_commerce_checkout_begin",
            btok,
            {
                "p_lines": lines,
                "p_shipping_method": flat_ok[0]["method"],
                "p_payment_rail": "stripe",
                "p_delivery": {"shipping_modality": "shop_to_home", "line1": "QA"},
                "p_client_idempotency_key": idem,
            },
        )
        aid = bb.get("checkout_attempt_id") if isinstance(bb, dict) else None
        att = None
        if aid:
            cur.execute(
                "select shipping_cents, total_cents, shipping_method, status from public.commerce_checkout_attempts where id=%s::uuid",
                (aid,),
            )
            att = cur.fetchone()
            cur.execute(
                "update public.commerce_checkout_attempts set status='payment_abandoned' where id=%s::uuid",
                (aid,),
            )
            cur.execute(
                "update public.orders set status='cancelado' where checkout_attempt_id=%s::uuid and status in ('reserva_pendente','aguardando_pagamento')",
                (aid,),
            )
            cur.execute(
                "update public.commerce_checkout_holds set released_at=coalesce(released_at,now()) where attempt_id=%s::uuid and released_at is null",
                (aid,),
            )
            conn.commit()
        begin_ctt = {"http": cb, "body_ok": bb.get("ok") if isinstance(bb, dict) else None, "error": bb.get("error") if isinstance(bb, dict) else None, "attempt": dict(att) if att else None}
        out["findings"]["C245-F-004"] = {
            "title": "checkout_begin accepts flat CTT/alias shipping",
            "begin": begin_ctt,
            "classification": "FAIL" if begin_ctt.get("body_ok") and att and int(att.get("shipping_cents") or -1) == 350 else (
                "PASS" if begin_ctt.get("body_ok") is False else "PARTIAL"
            ),
            "severity": "P2" if begin_ctt.get("body_ok") and att and int(att.get("shipping_cents") or -1) == 350 else None,
            "novelty": "NOVA",
        }
    else:
        out["findings"]["C245-F-004"] = {"classification": "BLOCKED", "why": "no flat method"}

    # --- F-005: set_order_delivery_hand on unpaid ---
    cur.execute(
        """
        select id::text, status, delivery_snapshot_at, shipping_method, shipping_modality,
               coalesce(amount_paid_cents,0) as paid
        from public.orders
        where buyer_id=%s::uuid and seller_id=%s::uuid
          and coalesce(amount_paid_cents,0)=0
          and status in ('reserva_pendente','aguardando_pagamento','cancelado')
        order by created_at desc nulls last limit 1
        """,
        (BUYER_ID, SELLER_ID),
    )
    o = cur.fetchone()
    if not o and products:
        idem = f"qa245a-hand-{uuid.uuid4()}"
        cb, bb = http(
            "POST",
            "/rest/v1/rpc/batata_commerce_checkout_begin",
            btok,
            {
                "p_lines": lines,
                "p_shipping_method": "Envio Transportadora (DPD)",
                "p_payment_rail": "stripe",
                "p_delivery": {"delivery_point_ref": "PT12345", "shipping_modality": "shop_to_shop"},
                "p_client_idempotency_key": idem,
            },
        )
        aid = bb.get("checkout_attempt_id") if isinstance(bb, dict) else None
        if aid:
            cur.execute(
                "select id::text, status, delivery_snapshot_at, shipping_method, shipping_modality, coalesce(amount_paid_cents,0) as paid from public.orders where checkout_attempt_id=%s::uuid limit 1",
                (aid,),
            )
            o = cur.fetchone()
    hand_rpc = None
    if o:
        ch, bh = http("POST", "/rest/v1/rpc/batata_set_order_delivery_hand", btok, {"p_order_id": o["id"]})
        cur.execute(
            "select shipping_modality, shipping_cents_charged, shipping_method from public.orders where id=%s::uuid",
            (o["id"],),
        )
        after = cur.fetchone()
        hand_rpc = {"order": dict(o), "http": ch, "body": bh, "after": dict(after) if after else None}
        # cleanup
        try:
            cur.execute(
                "update public.orders set status='cancelado' where id=%s::uuid and status in ('reserva_pendente','aguardando_pagamento')",
                (o["id"],),
            )
            cur.execute(
                "update public.commerce_checkout_attempts set status='payment_abandoned' where id=(select checkout_attempt_id from public.orders where id=%s::uuid)",
                (o["id"],),
            )
            conn.commit()
        except Exception:
            conn.rollback()
    forced = (
        hand_rpc
        and isinstance(hand_rpc.get("body"), dict)
        and hand_rpc["body"].get("ok") is True
        and (hand_rpc.get("after") or {}).get("shipping_modality") == "hand"
    )
    out["findings"]["C245-F-005"] = {
        "title": "batata_set_order_delivery_hand on unpaid/carrier order",
        "result": hand_rpc,
        "classification": "FAIL" if forced else ("PASS" if hand_rpc and isinstance(hand_rpc.get("body"), dict) and hand_rpc["body"].get("ok") is False else "PARTIAL"),
        "severity": "P2" if forced else None,
        "novelty": "RESIDUAL_243",
    }

    # --- F-006 GoTrue enum ---
    ce, be = http("POST", "/auth/v1/recover", None, {"email": z.os.environ["PROD_TEST_BUYER_H1132_EMAIL"]})
    cm, bm = http("POST", "/auth/v1/recover", None, {"email": "qa-nonexist-245@fleaber.invalid"})
    out["findings"]["C245-F-006"] = {
        "title": "GoTrue recover email enumeration",
        "exists": {"http": ce},
        "missing": {"http": cm},
        "classification": "FAIL" if ce != cm else "PASS",
        "severity": "P2" if ce != cm else None,
        "novelty": "HISTORICA_220",
    }

    # --- F-007 auth-recover fleaber:// evil ---
    cr, br = http(
        "POST",
        "/functions/v1/auth-recover",
        None,
        {"email": "qa-nonexist-245@fleaber.invalid", "redirect_to": "fleaber://evil.hijack/token"},
    )
    out["findings"]["C245-F-007"] = {
        "title": "auth-recover accepts fleaber:// arbitrary path",
        "http": cr,
        "body": br,
        "classification": "PARTIAL",
        "severity": "P2",
        "novelty": "NOVA",
        "note": "Edge returns uniform ok; code allows any fleaber:// — confirm via code+logs; cannot see GoTrue payload without secrets",
    }

    # --- F-008 Connect buyer ---
    cp, bp = http("POST", "/functions/v1/create-connect-account", btok, {"amount": 100})
    out["findings"]["C245-F-008"] = {
        "title": "Buyer create-connect-account / payout",
        "http": cp,
        "body": bp if isinstance(bp, dict) else str(bp)[:200],
        "classification": "FAIL" if cp < 300 and isinstance(bp, dict) and (bp.get("url") or bp.get("ok") is True) else "PASS",
        "severity": "P2" if cp < 300 and isinstance(bp, dict) and bp.get("url") else None,
        "novelty": "FECHO_234" if cp >= 400 else "REGRESSAO",
    }

    # --- F-009 chat last_message spoof ---
    cur.execute(
        """
        select id::text, last_message from public.chats
        where (user_a=%s::uuid and user_b=%s::uuid) or (user_a=%s::uuid and user_b=%s::uuid)
        limit 1
        """,
        (BUYER_ID, SELLER_ID, SELLER_ID, BUYER_ID),
    )
    chat = cur.fetchone()
    if chat:
        before = chat.get("last_message")
        spoof = "cancelamento aceite"
        cu, bu = http(
            "PATCH",
            f"/rest/v1/chats?id=eq.{chat['id']}&select=id,last_message",
            btok,
            {"last_message": spoof},
        )
        cur.execute("select last_message from public.chats where id=%s::uuid", (chat["id"],))
        after = (cur.fetchone() or {}).get("last_message")
        mutated = after == spoof and after != before
        if mutated and before is not None:
            cur.execute("update public.chats set last_message=%s where id=%s::uuid", (before, chat["id"]))
            conn.commit()
        out["findings"]["C245-F-009"] = {
            "title": "JWT spoof chats.last_message after 94404",
            "http": cu,
            "before": before,
            "after": after,
            "mutated": mutated,
            "classification": "FAIL" if mutated else "PASS",
            "severity": "P3" if mutated else None,
            "novelty": "REGRESSAO" if mutated else "FECHO_244",
        }
    else:
        out["findings"]["C245-F-009"] = {"classification": "BLOCKED", "why": "no chat"}

    # --- F-010 pairing anon ---
    cpa, bpa = http(
        "POST",
        "/rest/v1/rpc/batata_ps_create_pairing",
        None,
        {"p_seller_id": SELLER_ID, "p_label": "qa245"},
    )
    out["findings"]["C245-F-010"] = {
        "title": "Anon batata_ps_create_pairing",
        "http": cpa,
        "body": bpa if not isinstance(bpa, dict) else {k: bpa.get(k) for k in list(bpa)[:6]},
        "classification": "FAIL" if cpa < 300 and isinstance(bpa, dict) and (bpa.get("ok") is True or bpa.get("code")) else "PASS",
        "severity": "P2" if cpa < 300 and isinstance(bpa, dict) and bpa.get("ok") else None,
        "novelty": "FECHO_244" if cpa >= 400 else "REGRESSAO",
    }

    (OUT / "prod_hunt_245a.json").write_text(
        json.dumps(out, indent=2, ensure_ascii=False, default=str), encoding="utf-8"
    )
    print(json.dumps({k: v.get("classification") for k, v in out["findings"].items()}, indent=2, ensure_ascii=False))
    conn.close()


if __name__ == "__main__":
    main()
