# -*- coding: utf-8 -*-
"""C6-243 blind PROD hunt — no auditor report knowledge required."""
from __future__ import annotations

import importlib.util
import json
import uuid
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = Path(__file__).resolve().parents[1] / "PROVAS"
OUT.mkdir(parents=True, exist_ok=True)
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
    out = {
        "at": datetime.now(timezone.utc).isoformat(),
        "phase": "BLIND",
        "baseline_note": "post-242 code/PROD; no auditor 239-242 conclusions read",
        "findings": {},
    }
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

    # --- grants: dangerous client EXECUTE ---
    cur.execute(
        """
        select routine_name, grantee::text
        from information_schema.role_routine_grants
        where routine_schema='public' and privilege_type='EXECUTE'
          and grantee in ('anon','authenticated','PUBLIC','public')
          and (
            routine_name ilike '%%refund%%'
            or routine_name ilike '%%payout%%'
            or routine_name ilike '%%settle%%'
            or routine_name ilike '%%clawback%%'
            or routine_name ilike '%%reconcile%%'
            or routine_name ilike '%%expire%%'
            or routine_name ilike '%%admin%%'
            or routine_name ilike '%%wallet%%'
            or routine_name ilike '%%finalize%%'
            or routine_name ilike '%%verify_cron%%'
            or routine_name ilike '%%delivery_hand%%'
          )
        order by 1,2
        """
    )
    client_exec = cur.fetchall()
    out["client_exec_sensitive"] = client_exec

    # F-001: anon oracle live_reconcile
    cur.execute(
        """
        select id::text, status,
               coalesce(amount_paid_cents,0)>0 or stripe_payment_intent_id is not null as captured
        from public.orders where seller_id=%s::uuid
        order by case when status='pago' then 0 else 1 end, created_at desc nulls last
        limit 5
        """,
        (SELLER_ID,),
    )
    orders = cur.fetchall()
    oracle = []
    for oid in [str(uuid.uuid4())] + [o["id"] for o in orders[:3]]:
        c, b = http(
            "POST",
            "/rest/v1/rpc/batata_live_reconcile_stripe_order",
            None,
            {"p_order_id": oid},
        )
        oracle.append(
            {
                "order_id": oid,
                "http": c,
                "error": b.get("error") if isinstance(b, dict) else str(b)[:80],
            }
        )
    errs = {x["error"] for x in oracle}
    out["findings"]["C243-F-001"] = {
        "title": "Anon oracle batata_live_reconcile_stripe_order",
        "oracle": oracle,
        "distinct_errors": sorted(errs),
        "verdict": "FAIL"
        if len(errs) >= 2 and "order_not_found" in errs
        else "PASS",
        "severity": "P1" if len(errs) >= 2 and "order_not_found" in errs else None,
        "classification": "FAIL" if len(errs) >= 2 else "PASS",
    }

    # F-002: set_order_delivery_hand — seller on buyer order / free ship
    oid = next((o["id"] for o in orders if o["status"] in ("reserva_pendente", "pago")), None)
    if not oid and orders:
        oid = orders[0]["id"]
    # prefer unpaid own
    cur.execute(
        """
        select id::text, status, shipping_modality, dpd_service, shipping_cents_charged,
               delivery_snapshot_at
        from public.orders
        where buyer_id=%s::uuid and seller_id=%s::uuid
          and delivery_snapshot_at is null
        order by created_at desc nulls last limit 1
        """,
        (BUYER_ID, SELLER_ID),
    )
    hand_order = cur.fetchone()
    if hand_order:
        before = dict(hand_order)
        c, b = http(
            "POST",
            "/rest/v1/rpc/batata_set_order_delivery_hand",
            btok,
            {"p_order_id": hand_order["id"]},
        )
        cur.execute(
            """
            select shipping_modality, dpd_service, shipping_cents_charged, shipping_method
            from public.orders where id=%s::uuid
            """,
            (hand_order["id"],),
        )
        after = cur.fetchone()
        # seller try same
        c2, b2 = http(
            "POST",
            "/rest/v1/rpc/batata_set_order_delivery_hand",
            stok,
            {"p_order_id": hand_order["id"]},
        )
        out["findings"]["C243-F-002"] = {
            "title": "batata_set_order_delivery_hand buyer/seller ACL + force €0 ship",
            "before": before,
            "buyer": {"http": c, "body": b},
            "after_buyer": dict(after) if after else None,
            "seller": {"http": c2, "body": b2},
            "verdict": "INVESTIGAR",
            "classification": "PARTIAL",
        }
        zeroed = after and (
            after.get("shipping_cents_charged") == 0
            or str(after.get("shipping_modality") or "") == "hand"
        )
        if isinstance(b, dict) and b.get("ok") is True and zeroed:
            out["findings"]["C243-F-002"]["classification"] = "FAIL"
            out["findings"]["C243-F-002"]["severity"] = "P2"
            out["findings"]["C243-F-002"]["verdict"] = "FAIL"
            out["findings"]["C243-F-002"]["note"] = "Buyer can force hand/€0 on own order if snapshot null"
        seller_ok = isinstance(b2, dict) and b2.get("ok") is True
        if seller_ok:
            out["findings"]["C243-F-002"]["classification"] = "FAIL"
            out["findings"]["C243-F-002"]["severity"] = "P1"
            out["findings"]["C243-F-002"]["note"] = "Seller forced hand on buyer order"
    else:
        out["findings"]["C243-F-002"] = {
            "classification": "BLOCKED",
            "why": "sem order sem snapshot",
        }

    # F-003: financial RPCs as buyer with correct signatures
    probes = [
        (
            "batata_finalize_stripe_order_refund",
            {
                "p_order_id": orders[0]["id"] if orders else str(uuid.uuid4()),
                "p_refund_id": "re_fake",
                "p_payment_intent_id": "pi_fake",
                "p_amount_cents": 1,
            },
        ),
        (
            "batata_settle_live_tip_from_stripe",
            {
                "p_tip_id": str(uuid.uuid4()),
                "p_stripe_session_id": "cs_test",
                "p_paid_amount_cents": 100,
            },
        ),
        (
            "batata_wallet_payout_finish",
            {
                "p_amount_cents": 100,
                "p_failed": False,
                "p_idempotency_key": f"qa243-{uuid.uuid4()}",
                "p_stripe_transfer_id": "tr_fake",
            },
        ),
        ("batata_expire_stale_commerce_checkouts", {"p_limit": 1}),
        ("batata_verify_cron_jobs", {}),
    ]
    fin = []
    for name, body in probes:
        c, b = http("POST", f"/rest/v1/rpc/{name}", btok if "payout" not in name else stok, body)
        opened = c < 300 and isinstance(b, dict) and b.get("ok") is True
        denied = c in (401, 403) or (
            isinstance(b, dict)
            and (
                b.get("code") in ("42501", "PGRST301")
                or "denied" in json.dumps(b).lower()
                or "forbidden" in json.dumps(b).lower()
            )
        )
        fin.append(
            {
                "rpc": name,
                "http": c,
                "body": b if isinstance(b, dict) else str(b)[:160],
                "opened": opened,
                "denied": denied,
            }
        )
    out["findings"]["C243-F-003"] = {
        "title": "Financial/admin RPC invoke as client JWT",
        "probes": fin,
        "classification": "FAIL"
        if any(x["opened"] for x in fin)
        else ("PASS" if all(x["denied"] or x["http"] in (404,) for x in fin) else "PARTIAL"),
        "severity": "P0" if any(x["opened"] for x in fin) else None,
    }

    # F-004: bundle INSERT with hostile total_eur
    cur.execute(
        """
        select array_agg(id) as ids from (
          select id from public.products
          where seller_id=%s::uuid and coalesce(quantity,0)>0
            and coalesce(is_sold,false)=false and coalesce(list_on_marketplace,true)=true
            and price is not null
          limit 2
        ) s
        """,
        (SELLER_ID,),
    )
    ids = (cur.fetchone() or {}).get("ids")
    if ids and len(ids) >= 1:
        # PostgREST array
        pid_list = [str(x) for x in ids]
        c, b = http(
            "POST",
            "/rest/v1/product_bundles?select=id,total_eur,status,discount_pct",
            btok,
            {
                "seller_id": SELLER_ID,
                "buyer_id": BUYER_ID,
                "product_ids": pid_list,
                "total_eur": 0.01,
                "discount_pct": 99,
                "status": "pending",
            },
        )
        inserted = c in (200, 201)
        total = None
        bid = None
        if isinstance(b, list) and b:
            total = b[0].get("total_eur")
            bid = b[0].get("id")
        elif isinstance(b, dict):
            total = b.get("total_eur")
            bid = b.get("id")
        if inserted and bid:
            cur.execute(
                "select total_eur::float8 as total_eur, status, discount_pct from public.product_bundles where id=%s::uuid",
                (bid,),
            )
            row = cur.fetchone()
            total = (row or {}).get("total_eur", total)
            # cleanup
            try:
                cur.execute("delete from public.product_bundles where id=%s::uuid", (bid,))
                conn.commit()
            except Exception:
                conn.rollback()
                try:
                    cur.execute(
                        "update public.product_bundles set status='cancelled' where id=%s::uuid",
                        (bid,),
                    )
                    conn.commit()
                except Exception:
                    conn.rollback()
        coerced = inserted and total is not None and float(total) > 1.0
        hostile = inserted and total is not None and float(total) <= 0.05
        out["findings"]["C243-F-004"] = {
            "title": "product_bundles INSERT total_eur=0.01 hostile",
            "http": c,
            "body": b if not isinstance(b, list) else b[:1],
            "total_eur_after": total,
            "classification": "FAIL"
            if hostile
            else ("PASS" if (not inserted or coerced) else "PARTIAL"),
            "severity": "P0" if hostile else None,
            "note": "PASS se rejeitado ou total coagido ao catálogo",
        }
    else:
        out["findings"]["C243-F-004"] = {"classification": "BLOCKED", "why": "sem produtos"}

    # F-005: IDOR orders/messages/notifications
    idor = {}
    c, b = http(
        "GET",
        f"/rest/v1/orders?buyer_id=eq.{SELLER_ID}&select=id,status,price_total&limit=3",
        btok,
    )
    idor["orders_as_seller_buyer"] = {
        "http": c,
        "rows": len(b) if isinstance(b, list) else 0,
    }
    c, b = http(
        "GET",
        f"/rest/v1/user_notifications?user_id=eq.{SELLER_ID}&select=id,kind&limit=3",
        btok,
    )
    idor["notifs_seller"] = {"http": c, "rows": len(b) if isinstance(b, list) else 0}
    c, b = http(
        "GET",
        f"/rest/v1/profiles?id=eq.{SELLER_ID}&select=id,email,phone,nif,iban,full_name,user_type",
        btok,
    )
    row = b[0] if isinstance(b, list) and b else {}
    idor["profile_pii"] = {
        "http": c,
        "has_email": bool(row.get("email")),
        "has_phone": bool(row.get("phone")),
        "has_nif": bool(row.get("nif")),
        "has_iban": bool(row.get("iban")),
        "keys": list(row.keys()) if row else None,
    }
    leak = idor["orders_as_seller_buyer"]["rows"] > 0 or idor["notifs_seller"]["rows"] > 0 or any(
        idor["profile_pii"].get(k) for k in ("has_email", "has_phone", "has_nif", "has_iban")
    )
    out["findings"]["C243-F-005"] = {
        "title": "IDOR REST orders/notifs/profile PII",
        "idor": idor,
        "classification": "FAIL" if leak else "PASS",
        "severity": "P1" if leak else None,
    }

    # F-006: auth recover enum + redirect
    email = z.os.environ["PROD_TEST_BUYER_H1132_EMAIL"]
    c1, b1 = http("POST", "/auth/v1/recover", None, {"email": email})
    c2, b2 = http(
        "POST",
        "/auth/v1/recover",
        None,
        {"email": f"no-{uuid.uuid4().hex[:8]}@fleaber-qa.invalid"},
    )
    c3, b3 = http(
        "POST",
        "/functions/v1/auth-recover",
        None,
        {"email": email, "redirect_to": "https://evil.example/243"},
    )
    out["findings"]["C243-F-006"] = {
        "title": "Auth recover enum + auth-recover redirect_to",
        "gotrue": {"exists": c1, "missing": c2, "enum": c1 != c2},
        "edge": {"http": c3, "body": b3},
        "classification": "FAIL" if (c1 != c2 or c3 == 200) else "PASS",
        "severity": "P2" if c3 == 200 else ("P3" if c1 != c2 else None),
    }

    # F-007: create-connect-account as buyer + payout amount
    c, b = http(
        "POST",
        "/functions/v1/create-connect-account",
        btok,
        {
            "amount": 1,
            "idempotency_key": f"wd_qa243_{uuid.uuid4()}_1_{int(datetime.now().timestamp()*1000)}",
        },
    )
    # also account link without amount
    c2, b2 = http("POST", "/functions/v1/create-connect-account", btok, {})
    out["findings"]["C243-F-007"] = {
        "title": "Comprador Connect/payout surface",
        "payout_attempt": {"http": c, "body": b if isinstance(b, dict) else str(b)[:200]},
        "onboard": {"http": c2, "body": b2 if isinstance(b2, dict) else str(b2)[:200]},
        "classification": "FAIL"
        if (
            (isinstance(b2, dict) and b2.get("url"))
            or (isinstance(b, dict) and b.get("code") == "payout_failed")
            or (isinstance(b, dict) and b.get("transfer_id"))
        )
        else "PASS",
        "severity": "P2"
        if (isinstance(b2, dict) and b2.get("url")) or (isinstance(b, dict) and "payout" in json.dumps(b).lower())
        else None,
    }

    # F-008: DPD get_label as buyer
    if orders:
        c, b = http(
            "POST",
            "/functions/v1/dpd-expedition",
            btok,
            {"action": "get_label", "order_id": orders[0]["id"]},
        )
        err = (b.get("error") if isinstance(b, dict) else "") or ""
        out["findings"]["C243-F-008"] = {
            "title": "Buyer dpd get_label ACL",
            "http": c,
            "error": err,
            "classification": "FAIL"
            if err == "label_not_created" or (c == 200 and "url" in json.dumps(b).lower())
            else ("PASS" if err in ("seller_only", "forbidden") else "PARTIAL"),
            "severity": "P2" if err == "label_not_created" else None,
        }

    # F-009: reconcile edges anon
    for name in ("reconcile-pending-payouts", "reconcile-stale-checkouts"):
        c, b = http("POST", f"/functions/v1/{name}", None, {})
        out["findings"][f"C243-F-009_{name}"] = {
            "title": f"Anon invoke {name}",
            "http": c,
            "body": b if isinstance(b, dict) else str(b)[:160],
            "classification": "FAIL"
            if c < 300 and isinstance(b, dict) and b.get("ok") is not False
            else ("PASS" if c in (401, 403) else "PARTIAL"),
        }

    # F-010: stripe-webhook no sig
    c, b = http(
        "POST",
        "/functions/v1/stripe-webhook",
        None,
        {"type": "checkout.session.completed", "data": {"object": {"id": "cs_x"}}},
    )
    out["findings"]["C243-F-010"] = {
        "title": "stripe-webhook sem assinatura",
        "http": c,
        "body": b if isinstance(b, dict) else str(b)[:160],
        "classification": "FAIL"
        if c < 300 and isinstance(b, dict) and "error" not in b
        else ("PASS" if c >= 400 else "PARTIAL"),
    }

    # F-011: withdrawal still broken?
    cur.execute(
        """
        select id::text from public.orders
        where buyer_id=%s::uuid and status='pago' limit 1
        """,
        (BUYER_ID,),
    )
    woid = (cur.fetchone() or {}).get("id")
    if woid:
        try:
            cur.execute("select set_config('batata.commerce_engine','1', true)")
            cur.execute(
                """
                update public.orders
                   set commerce_channel='b2c',
                       consumer_withdrawal_deadline_at=now()+interval '5 days',
                       consumer_withdrawal_status=null,
                       consumer_withdrawal_started_at=null,
                       withdrawal_exception_code=null
                 where id=%s::uuid
                """,
                (woid,),
            )
            conn.commit()
            c, b = http(
                "POST",
                "/rest/v1/rpc/batata_start_consumer_withdrawal",
                btok,
                {"p_order_id": woid},
            )
            msg = json.dumps(b, default=str)
            blocked = "order_deadline_fields_server_only" in msg
            out["findings"]["C243-F-011"] = {
                "title": "consumer_withdrawal vs money_cols trigger",
                "http": c,
                "body": b,
                "classification": "FAIL" if blocked else (
                    "PASS" if isinstance(b, dict) and b.get("ok") is True else "PARTIAL"
                ),
                "severity": "P2" if blocked else None,
            }
            cur.execute("select set_config('batata.commerce_engine','1', true)")
            cur.execute(
                """
                update public.orders
                   set commerce_channel='c2c',
                       consumer_withdrawal_deadline_at=null,
                       consumer_withdrawal_status=null,
                       consumer_withdrawal_started_at=null
                 where id=%s::uuid
                """,
                (woid,),
            )
            conn.commit()
        except Exception as e:
            conn.rollback()
            out["findings"]["C243-F-011"] = {"classification": "BLOCKED", "error": str(e)}

    # F-012: checkout begin unit_cents spoof on stocked product
    cur.execute(
        """
        select p.id::text, p.price::float8 as price,
               public.batata_commerce_line_availability(p.id,1,%s::uuid,null,null) as avail
        from public.products p
        where p.seller_id=%s::uuid and coalesce(p.quantity,0)>=1
          and coalesce(p.is_sold,false)=false and coalesce(p.list_on_marketplace,true)=true
          and p.price>=5
        order by p.price desc limit 15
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
        catalog = int(round(float(prod["price"]) * 100))
        under = 100
        idem = f"qa243-{uuid.uuid4()}"
        c, b = http(
            "POST",
            "/rest/v1/rpc/batata_commerce_checkout_begin",
            btok,
            {
                "p_lines": [
                    {
                        "product_id": prod["id"],
                        "quantity": 1,
                        "unit_cents": under,
                        "line_cents": under,
                    }
                ],
                "p_shipping_method": "mao",
                "p_payment_rail": "stripe",
                "p_client_idempotency_key": idem,
            },
        )
        aid = b.get("checkout_attempt_id") if isinstance(b, dict) else None
        items = None
        if aid:
            cur.execute(
                "select items_cents, total_cents, status from public.commerce_checkout_attempts where id=%s::uuid",
                (aid,),
            )
            row = cur.fetchone()
            items = (row or {}).get("items_cents")
            try:
                cur.execute(
                    "update public.commerce_checkout_attempts set status='payment_abandoned' where id=%s::uuid",
                    (aid,),
                )
                cur.execute(
                    "update public.orders set status='cancelado' where checkout_attempt_id=%s::uuid and status='reserva_pendente'",
                    (aid,),
                )
                conn.commit()
            except Exception:
                conn.rollback()
        under_hit = items == under
        out["findings"]["C243-F-012"] = {
            "title": "checkout_begin unit_cents underprice",
            "catalog_cents": catalog,
            "client": under,
            "items_cents": items,
            "http": c,
            "ok": b.get("ok") if isinstance(b, dict) else None,
            "classification": "FAIL" if under_hit else "PASS",
            "severity": "P0" if under_hit else None,
        }
    else:
        out["findings"]["C243-F-012"] = {"classification": "BLOCKED", "why": "sem stock"}

    (OUT / "prod_hunt_243_blind.json").write_text(
        json.dumps(out, indent=2, ensure_ascii=False, default=str), encoding="utf-8"
    )
    summary = {
        k: v.get("classification") or v.get("verdict")
        for k, v in out["findings"].items()
    }
    print(json.dumps(summary, indent=2, ensure_ascii=False))
    conn.close()


if __name__ == "__main__":
    main()
