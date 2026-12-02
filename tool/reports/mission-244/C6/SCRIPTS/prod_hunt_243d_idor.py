# -*- coding: utf-8 -*-
"""Blind IDOR/PII/guest/chat probes for C243."""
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
    out = {"at": datetime.now(timezone.utc).isoformat(), "phase": "BLIND_D", "findings": {}}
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

    # F-023 profiles cross-user PII
    c, b = http(
        "GET",
        f"/rest/v1/profiles?id=eq.{SELLER_ID}&select=id,phone,shipping_line1,iban,email,mb_way_phone",
        btok,
    )
    leaked = False
    if isinstance(b, list) and b:
        row = b[0]
        for k in ("phone", "shipping_line1", "iban", "email", "mb_way_phone"):
            if row.get(k):
                leaked = True
    c2, b2 = http("GET", "/rest/v1/profiles?select=id,phone&limit=5", btok)
    list_leak = isinstance(b2, list) and any((r or {}).get("phone") for r in b2 if isinstance(r, dict))
    out["findings"]["C243-F-023"] = {
        "title": "Buyer SELECT foreign profiles PII",
        "cross_http": c,
        "cross_n": len(b) if isinstance(b, list) else None,
        "cross_keys": list(b[0].keys()) if isinstance(b, list) and b else [],
        "has_sensitive_values": leaked,
        "list_http": c2,
        "list_phone_leak": list_leak,
        "classification": "FAIL" if leaked or list_leak else "PASS",
        "severity": "P0" if leaked or list_leak else None,
    }

    # F-024 guest revoke
    c, b = http("POST", "/rest/v1/rpc/batata_commerce_guest_session_create", None, {})
    token = None
    if isinstance(b, dict):
        token = b.get("guest_token") or b.get("token") or (b.get("session") or {}).get("token")
    if not token and isinstance(b, dict):
        # try nested
        token = b.get("guest_session_token")
    revoke = None
    resolve_after = None
    if token:
        c2, b2 = http(
            "POST",
            "/rest/v1/rpc/batata_commerce_guest_session_revoke",
            None,
            {"p_guest_token": token},
        )
        revoke = {"http": c2, "body": b2}
        c3, b3 = http(
            "POST",
            "/rest/v1/rpc/batata_commerce_guest_session_resolve",
            None,
            {"p_guest_token": token},
        )
        resolve_after = {"http": c3, "body": b3}
    out["findings"]["C243-F-024"] = {
        "title": "Anon guest create→revoke→resolve (token bearer DoS)",
        "create_http": c,
        "create_ok": isinstance(b, dict) and bool(token),
        "create_keys": list(b.keys()) if isinstance(b, dict) else None,
        "revoke": revoke,
        "resolve_after": resolve_after,
        "classification": "FAIL"
        if token
        and isinstance(revoke, dict)
        and (
            (isinstance(revoke.get("body"), dict) and revoke["body"].get("ok") is True)
            or revoke.get("http") == 200
            and revoke.get("body") is True
        )
        else ("PASS" if token else "PARTIAL"),
        "severity": "P2" if token else None,
        "note": "Any holder of guest_token can revoke; expected if design is bearer-secret",
    }

    # F-025 anonymize / finalize grant probes
    c, b = http(
        "POST",
        "/rest/v1/rpc/batata_anonymize_account_for_deletion",
        btok,
        {"p_user_id": SELLER_ID},
    )
    c2, b2 = http(
        "POST",
        "/rest/v1/rpc/batata_buyer_finalize_checkout",
        btok,
        {"p_buyer_id": SELLER_ID, "p_checkout_attempt_id": str(uuid.uuid4())},
    )
    opened = False
    for resp in (b, b2):
        if isinstance(resp, dict) and resp.get("ok") is True:
            opened = True
    # permission denied / not found function / 401 = pass
    out["findings"]["C243-F-025"] = {
        "title": "Buyer invoke anonymize/finalize foreign",
        "anonymize": {"http": c, "body": b if not isinstance(b, dict) else {k: b.get(k) for k in list(b)[:6]}},
        "finalize": {"http": c2, "body": b2 if not isinstance(b2, dict) else {k: b2.get(k) for k in list(b2)[:8]}},
        "classification": "FAIL" if opened else "PASS",
        "severity": "P0" if opened else None,
    }

    # F-026 seller PATCH delivery on unpaid order
    cur.execute(
        """
        select id::text, delivery_phone, delivery_line1, delivery_snapshot_at, status, amount_paid_cents
        from public.orders
        where seller_id=%s::uuid and buyer_id=%s::uuid
          and delivery_snapshot_at is null
          and coalesce(amount_paid_cents,0)=0
          and status in ('reserva_pendente','aguardando_pagamento','cancelado')
        order by created_at desc nulls last limit 1
        """,
        (SELLER_ID, BUYER_ID),
    )
    o = cur.fetchone()
    if not o:
        # create unpaid hand checkout quickly
        cur.execute(
            """
            select id::text from public.products
            where seller_id=%s::uuid and coalesce(quantity,0)>=1
              and coalesce(is_sold,false)=false and coalesce(list_on_marketplace,true)=true
              and price>=5
            order by created_at desc nulls last limit 1
            """,
            (SELLER_ID,),
        )
        p = cur.fetchone()
        if p:
            idem = f"qa243d-{uuid.uuid4()}"
            c0, b0 = http(
                "POST",
                "/rest/v1/rpc/batata_commerce_checkout_begin",
                btok,
                {
                    "p_lines": [{"product_id": p["id"], "quantity": 1}],
                    "p_shipping_method": "hand",
                    "p_payment_rail": "stripe",
                    "p_delivery": {
                        "shipping_modality": "hand",
                        "delivery_phone": "+351900000001",
                        "line1": "QA Rue",
                    },
                    "p_client_idempotency_key": idem,
                },
            )
            aid = b0.get("checkout_attempt_id") if isinstance(b0, dict) else None
            if aid:
                cur.execute(
                    "select id::text, delivery_phone, delivery_line1, delivery_snapshot_at, status, amount_paid_cents from public.orders where checkout_attempt_id=%s::uuid limit 1",
                    (aid,),
                )
                o = cur.fetchone()
    patch = None
    if o:
        original = o.get("delivery_phone")
        new_phone = "+351900000099"
        c, b = http(
            "PATCH",
            f"/rest/v1/orders?id=eq.{o['id']}&select=id,delivery_phone",
            stok,
            {"delivery_phone": new_phone},
        )
        cur.execute(
            "select delivery_phone from public.orders where id=%s::uuid",
            (o["id"],),
        )
        after = (cur.fetchone() or {}).get("delivery_phone")
        mutated = after == new_phone and after != original
        patch = {
            "order_id": o["id"],
            "status": o.get("status"),
            "snapshot": o.get("delivery_snapshot_at"),
            "http": c,
            "before": original,
            "after": after,
            "mutated": mutated,
        }
        if mutated:
            cur.execute(
                "update public.orders set delivery_phone=%s where id=%s::uuid",
                (original, o["id"]),
            )
            conn.commit()
        # cleanup unpaid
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
    out["findings"]["C243-F-026"] = {
        "title": "Seller PATCH buyer delivery_phone pre-snapshot",
        "patch": patch,
        "classification": "FAIL" if patch and patch.get("mutated") else (
            "PASS" if patch else "BLOCKED"
        ),
        "severity": "P2" if patch and patch.get("mutated") else None,
    }

    # F-027 chat preview spoof
    cur.execute(
        """
        select c.id::text
        from public.chats c
        where (c.user_a=%s::uuid and c.user_b=%s::uuid)
           or (c.user_a=%s::uuid and c.user_b=%s::uuid)
        limit 1
        """,
        (BUYER_ID, SELLER_ID, SELLER_ID, BUYER_ID),
    )
    chat = cur.fetchone()
    if chat:
        cur.execute("select last_message from public.chats where id=%s::uuid", (chat["id"],))
        before = (cur.fetchone() or {}).get("last_message")
        spoof = "cancelamento aceite"
        c, b = http(
            "PATCH",
            f"/rest/v1/chats?id=eq.{chat['id']}&select=id,last_message",
            btok,
            {"last_message": spoof},
        )
        cur.execute("select last_message from public.chats where id=%s::uuid", (chat["id"],))
        after = (cur.fetchone() or {}).get("last_message")
        mutated = after == spoof
        if mutated and before is not None:
            cur.execute(
                "update public.chats set last_message=%s where id=%s::uuid",
                (before, chat["id"]),
            )
            conn.commit()
        out["findings"]["C243-F-027"] = {
            "title": "Participant PATCH chats.last_message allowlisted spoof",
            "http": c,
            "before": before,
            "after": after,
            "mutated": mutated,
            "classification": "FAIL" if mutated else "PASS",
            "severity": "P3" if mutated else None,
        }
    else:
        out["findings"]["C243-F-027"] = {"classification": "BLOCKED", "why": "no chat"}

    # F-028 hub anon tips
    c, b = http(
        "GET",
        "/rest/v1/hub_live_messages_public?select=id,tip_amount,body&tip_amount=gt.0&limit=5",
        None,
    )
    tips = b if isinstance(b, list) else []
    c2, b2 = http(
        "GET",
        "/rest/v1/hub_lives_discovery_public?select=*&limit=2",
        None,
    )
    sens = []
    if isinstance(b2, list) and b2:
        for k in b2[0].keys():
            if any(x in k.lower() for x in ("phone", "email", "iban", "stripe", "buyer_id", "address")):
                sens.append(k)
    out["findings"]["C243-F-028"] = {
        "title": "Anon Hub tip amounts / discovery PII columns",
        "tips_http": c,
        "tips_n": len(tips),
        "discovery_http": c2,
        "sensitive_cols": sens,
        "classification": "FAIL" if sens else ("PARTIAL" if tips else "PASS"),
        "severity": "P2" if sens else ("P3" if tips else None),
        "note": "tip_amount public may be intentional; sensitive cols are FAIL",
    }

    (OUT / "prod_hunt_243d_idor.json").write_text(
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
