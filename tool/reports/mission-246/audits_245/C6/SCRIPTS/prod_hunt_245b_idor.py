# -*- coding: utf-8 -*-
"""C6-245 blind hunt B — IDOR delivery/status/wallet/admin."""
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

    # F-011 seller PATCH delivery unpaid
    cur.execute(
        """
        select id::text, delivery_phone, delivery_snapshot_at, status,
               coalesce(amount_paid_cents,0) as paid
        from public.orders
        where seller_id=%s::uuid and buyer_id=%s::uuid
          and delivery_snapshot_at is null
          and coalesce(amount_paid_cents,0)=0
        order by created_at desc nulls last limit 1
        """,
        (SELLER_ID, BUYER_ID),
    )
    o = cur.fetchone()
    if not o:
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
            idem = f"qa245b-{uuid.uuid4()}"
            c0, b0 = http(
                "POST",
                "/rest/v1/rpc/batata_commerce_checkout_begin",
                btok,
                {
                    "p_lines": [{"product_id": p["id"], "quantity": 1}],
                    "p_shipping_method": "hand",
                    "p_payment_rail": "stripe",
                    "p_delivery": {"shipping_modality": "hand", "delivery_phone": "+351900000001"},
                    "p_client_idempotency_key": idem,
                },
            )
            aid = b0.get("checkout_attempt_id") if isinstance(b0, dict) else None
            if aid:
                cur.execute(
                    "select id::text, delivery_phone, delivery_snapshot_at, status, coalesce(amount_paid_cents,0) as paid from public.orders where checkout_attempt_id=%s::uuid limit 1",
                    (aid,),
                )
                o = cur.fetchone()
    patch = None
    if o:
        original = o.get("delivery_phone")
        new_phone = "+351900000245"
        c, b = http(
            "PATCH",
            f"/rest/v1/orders?id=eq.{o['id']}&select=id,delivery_phone",
            stok,
            {"delivery_phone": new_phone},
        )
        cur.execute("select delivery_phone from public.orders where id=%s::uuid", (o["id"],))
        after = (cur.fetchone() or {}).get("delivery_phone")
        mutated = after == new_phone and after != original
        patch = {
            "order_id": o["id"],
            "status": o.get("status"),
            "paid": o.get("paid"),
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
    out["findings"]["C245-F-011"] = {
        "title": "Seller PATCH delivery_phone unpaid pre-snapshot",
        "patch": patch,
        "classification": "FAIL" if patch and patch.get("mutated") else ("PASS" if patch else "BLOCKED"),
        "severity": "P2" if patch and patch.get("mutated") else None,
        "novelty": "RESIDUAL_243",
    }

    # F-012 reopen cancelado_reembolsado → unpaid (read + dry attempt)
    cur.execute(
        """
        select id::text, status, coalesce(amount_paid_cents,0) as paid, buyer_id::text, seller_id::text
        from public.orders
        where status='cancelado_reembolsado'
          and (buyer_id=%s::uuid or seller_id=%s::uuid or buyer_id=%s::uuid or seller_id=%s::uuid)
        order by created_at desc nulls last limit 3
        """,
        (BUYER_ID, SELLER_ID, SELLER_ID, BUYER_ID),
    )
    rows = [dict(r) for r in cur.fetchall()]
    reopen = []
    for r in rows:
        # use buyer or seller token matching party
        tok = btok if r["buyer_id"] == BUYER_ID else stok
        c, b = http(
            "PATCH",
            f"/rest/v1/orders?id=eq.{r['id']}&select=id,status",
            tok,
            {"status": "reserva_pendente"},
        )
        cur.execute("select status from public.orders where id=%s::uuid", (r["id"],))
        after = (cur.fetchone() or {}).get("status")
        reopen.append(
            {
                "id": r["id"],
                "paid": r["paid"],
                "http": c,
                "before": r["status"],
                "after": after,
                "reopened": after == "reserva_pendente",
            }
        )
        if after == "reserva_pendente":
            cur.execute(
                "update public.orders set status='cancelado_reembolsado' where id=%s::uuid",
                (r["id"],),
            )
            conn.commit()
    # also count global
    cur.execute("select count(*)::int as n from public.orders where status='cancelado_reembolsado'")
    n_cr = (cur.fetchone() or {}).get("n")
    out["findings"]["C245-F-012"] = {
        "title": "Party reopen cancelado_reembolsado → reserva_pendente",
        "global_n": n_cr,
        "attempts": reopen,
        "classification": "FAIL" if any(x.get("reopened") for x in reopen) else (
            "PASS" if reopen else ("PARTIAL" if n_cr else "BLOCKED")
        ),
        "severity": "P1" if any(x.get("reopened") for x in reopen) else None,
        "novelty": "NOVA",
        "note": "If no QA rows, classification PARTIAL/BLOCKED — code denylist gap still noted as CODE",
    }

    # F-013 set_order_delivery_home on paid null-snapshot (QA only)
    cur.execute(
        """
        select id::text, status, delivery_snapshot_at, coalesce(amount_paid_cents,0) as paid,
               buyer_id::text
        from public.orders
        where buyer_id=%s::uuid
          and coalesce(amount_paid_cents,0)>0
          and delivery_snapshot_at is null
          and lower(status) in ('pago','premio_rifa','enviado','concluido')
        order by created_at desc nulls last limit 1
        """,
        (BUYER_ID,),
    )
    paid = cur.fetchone()
    home = None
    if paid:
        # capture before
        cur.execute(
            "select shipping_modality, delivery_line1, shipping_method from public.orders where id=%s::uuid",
            (paid["id"],),
        )
        before = cur.fetchone()
        c, b = http(
            "POST",
            "/rest/v1/rpc/batata_set_order_delivery_home",
            btok,
            {
                "p_order_id": paid["id"],
                "p_line1": "QA DO NOT KEEP",
                "p_city": "Lisboa",
                "p_postal_code": "1000-001",
                "p_country": "PT",
            },
        )
        cur.execute(
            "select shipping_modality, delivery_line1, shipping_method from public.orders where id=%s::uuid",
            (paid["id"],),
        )
        after = cur.fetchone()
        mutated = False
        if isinstance(b, dict) and b.get("ok") is True:
            mutated = True
            # revert line1 if changed
            if before:
                cur.execute(
                    "update public.orders set delivery_line1=%s, shipping_modality=%s where id=%s::uuid",
                    (before.get("delivery_line1"), before.get("shipping_modality"), paid["id"]),
                )
                conn.commit()
        home = {
            "order": dict(paid),
            "http": c,
            "body": b,
            "before": dict(before) if before else None,
            "after": dict(after) if after else None,
            "mutated": mutated,
        }
    out["findings"]["C245-F-013"] = {
        "title": "Buyer set_order_delivery_home on paid null-snapshot",
        "result": home,
        "classification": "FAIL" if home and home.get("mutated") else (
            "PASS" if home and isinstance(home.get("body"), dict) and home["body"].get("ok") is False else "BLOCKED"
        ),
        "severity": "P1" if home and home.get("mutated") else None,
        "novelty": "NOVA",
    }

    # F-014 profiles foreign PII
    c, b = http(
        "GET",
        f"/rest/v1/profiles?id=eq.{SELLER_ID}&select=id,phone,shipping_line1,iban",
        btok,
    )
    c2, b2 = http("GET", "/rest/v1/profiles?select=id,phone&limit=20", btok)
    rows = b2 if isinstance(b2, list) else []
    foreign_phone = [r for r in rows if r.get("id") != BUYER_ID and r.get("phone")]
    out["findings"]["C245-F-014"] = {
        "title": "Buyer profiles foreign PII",
        "cross_http": c,
        "cross": b if not isinstance(b, list) else b[:1],
        "list_foreign_phone_n": len(foreign_phone),
        "classification": "FAIL" if foreign_phone else "PASS",
        "severity": "P0" if foreign_phone else None,
        "novelty": "BASELINE",
    }

    # F-015 wallet refund/release as buyer on wrong state
    cur.execute(
        """
        select id::text, status from public.orders
        where buyer_id=%s::uuid and seller_id=%s::uuid
        order by created_at desc nulls last limit 1
        """,
        (BUYER_ID, SELLER_ID),
    )
    wo = cur.fetchone()
    wr = None
    wl = None
    if wo:
        c, b = http(
            "POST",
            "/rest/v1/rpc/batata_refund_buyer_wallet_for_order",
            btok,
            {"p_order_id": wo["id"]},
        )
        wr = {"http": c, "body": b}
        c2, b2 = http(
            "POST",
            "/rest/v1/rpc/batata_release_seller_wallet_for_order",
            btok,
            {"p_order_id": wo["id"]},
        )
        wl = {"http": c2, "body": b2}
    opened = False
    for resp in (wr, wl):
        if resp and isinstance(resp.get("body"), dict) and resp["body"].get("ok") is True:
            opened = True
        if resp and resp.get("body") is True:
            opened = True
    out["findings"]["C245-F-015"] = {
        "title": "Buyer wallet refund/release RPC on non-eligible order",
        "order": dict(wo) if wo else None,
        "refund": wr,
        "release": wl,
        "classification": "FAIL" if opened else "PASS",
        "severity": "P1" if opened else None,
        "novelty": "NOVA" if opened else "HARDENED",
    }

    # F-016 admin list as buyer
    c, b = http("POST", "/rest/v1/rpc/batata_admin_list_profiles", btok, {})
    out["findings"]["C245-F-016"] = {
        "title": "Buyer batata_admin_list_profiles",
        "http": c,
        "body": b if not isinstance(b, list) else f"rows={len(b)}",
        "classification": "FAIL" if isinstance(b, list) and len(b) > 0 else "PASS",
        "severity": "P0" if isinstance(b, list) and len(b) > 0 else None,
        "novelty": "BASELINE",
    }

    # F-017 guest revoke still works
    c, b = http("POST", "/rest/v1/rpc/batata_commerce_guest_session_create", None, {})
    token = b.get("guest_token") if isinstance(b, dict) else None
    rev = None
    if token:
        c2, b2 = http(
            "POST",
            "/rest/v1/rpc/batata_commerce_guest_session_revoke",
            None,
            {"p_guest_token": token},
        )
        rev = {"http": c2, "body": b2}
    out["findings"]["C245-F-017"] = {
        "title": "Anon guest create→revoke bearer",
        "create_ok": bool(token),
        "revoke": rev,
        "classification": "FAIL"
        if token and isinstance(rev, dict) and isinstance(rev.get("body"), dict) and rev["body"].get("ok") is True
        else ("PASS" if token is None else "PARTIAL"),
        "severity": "P2" if token else None,
        "novelty": "RESIDUAL_DESIGN",
    }

    # F-018 reconcile anon
    cur.execute(
        "select id::text from public.orders where stripe_payment_intent_id is not null order by created_at desc nulls last limit 1"
    )
    oid = (cur.fetchone() or {}).get("id")
    if oid:
        c, b = http(
            "POST",
            "/rest/v1/rpc/batata_live_reconcile_stripe_order",
            None,
            {"p_order_id": oid, "p_actor_id": None},
        )
        # try alternate param names
        if c == 404:
            c, b = http(
                "POST",
                f"/rest/v1/rpc/batata_live_reconcile_stripe_order",
                None,
                {"order_id": oid},
            )
        out["findings"]["C245-F-018"] = {
            "title": "Anon live_reconcile_stripe_order",
            "http": c,
            "body": b if not isinstance(b, dict) else {k: b.get(k) for k in list(b)[:8]},
            "classification": "PASS" if c in (401, 403) or (isinstance(b, dict) and b.get("code") in ("42501", "PGRST301")) else (
                "FAIL" if c == 200 and isinstance(b, dict) and "not_found" in str(b).lower() else "PARTIAL"
            ),
            "severity": "P1" if c == 200 and isinstance(b, dict) and any(x in str(b).lower() for x in ("not_found", "not_captured", "not_allowed")) else None,
            "novelty": "FECHO_234",
        }
    else:
        out["findings"]["C245-F-018"] = {"classification": "BLOCKED"}

    # F-019 pickup quote with ref (244.1 fix smoke)
    cur.execute(
        """
        select id::text from public.products
        where seller_id=%s::uuid and coalesce(quantity,0)>=1
          and coalesce(is_sold,false)=false and coalesce(list_on_marketplace,true)=true
        order by created_at desc nulls last limit 1
        """,
        (SELLER_ID,),
    )
    p1 = cur.fetchone()
    if p1:
        c, b = http(
            "POST",
            "/rest/v1/rpc/batata_commerce_quote_shipping_cents",
            btok,
            {
                "p_shipping_method": "pickup",
                "p_lines": [{"product_id": p1["id"], "quantity": 1}],
                "p_delivery": {"delivery_point_ref": "PT12345", "shipping_modality": "shop_to_shop"},
            },
        )
        c2, b2 = http(
            "POST",
            "/rest/v1/rpc/batata_commerce_quote_shipping_cents",
            btok,
            {
                "p_shipping_method": "dpd_pickup",
                "p_lines": [{"product_id": p1["id"], "quantity": 1}],
                "p_delivery": {"delivery_point_ref": "PT12345", "shipping_modality": "shop_to_shop"},
            },
        )
        out["findings"]["C245-F-019"] = {
            "title": "pickup/dpd_pickup quote with PUDO ref (244.1 smoke)",
            "pickup": {"http": c, "body": b if isinstance(b, int) else str(b)[:180]},
            "dpd_pickup": {"http": c2, "body": b2 if isinstance(b2, int) else str(b2)[:180]},
            "classification": "PASS" if (isinstance(b, int) and b > 0) or (isinstance(b2, int) and b2 > 0) else "PARTIAL",
            "severity": None,
            "novelty": "FECHO_244",
        }

    (OUT / "prod_hunt_245b_idor.json").write_text(
        json.dumps(out, indent=2, ensure_ascii=False, default=str), encoding="utf-8"
    )
    print(json.dumps({k: v.get("classification") for k, v in out["findings"].items()}, indent=2, ensure_ascii=False))
    conn.close()


if __name__ == "__main__":
    main()
