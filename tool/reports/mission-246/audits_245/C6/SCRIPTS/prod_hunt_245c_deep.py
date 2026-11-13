# -*- coding: utf-8 -*-
"""C6-245 blind hunt C — deepen CTT underpay, pairing sig, reconcile, home RPC unpaid→paid gate, messaging."""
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

    # Discover weight column values
    cur.execute(
        """
        select column_name from information_schema.columns
        where table_schema='public' and table_name='products'
          and column_name ilike '%weight%'
        """
    )
    wcols = [r["column_name"] for r in cur.fetchall()]
    # pick heaviest available product
    cur.execute(
        """
        select id::text, coalesce(shipping_weight_kg,0)::float8 as kg, price::float8
        from public.products
        where seller_id=%s::uuid and coalesce(quantity,0)>=1
          and coalesce(is_sold,false)=false and coalesce(list_on_marketplace,true)=true
        order by coalesce(shipping_weight_kg,0) desc, price desc
        limit 5
        """,
        (SELLER_ID,),
    )
    prods = [dict(r) for r in cur.fetchall()]
    heavy = prods[0] if prods else None
    cmp = None
    if heavy:
        lines = [{"product_id": heavy["id"], "quantity": 1}]
        c_ctt, b_ctt = http(
            "POST",
            "/rest/v1/rpc/batata_commerce_quote_shipping_cents",
            btok,
            {"p_shipping_method": "ctt", "p_lines": lines, "p_delivery": {}},
        )
        c_dpd, b_dpd = http(
            "POST",
            "/rest/v1/rpc/batata_commerce_quote_shipping_cents",
            btok,
            {
                "p_shipping_method": "Envio Transportadora (DPD)",
                "p_lines": lines,
                "p_delivery": {
                    "delivery_point_ref": "PT12345",
                    "shipping_modality": "shop_to_shop",
                },
            },
        )
        c_s2h, b_s2h = http(
            "POST",
            "/rest/v1/rpc/batata_commerce_quote_shipping_cents",
            btok,
            {
                "p_shipping_method": "Envio Transportadora (DPD)",
                "p_lines": lines,
                "p_delivery": {"shipping_modality": "shop_to_home", "delivery_point_provider": "home"},
            },
        )
        cmp = {
            "product": heavy,
            "weight_cols": wcols,
            "ctt": {"http": c_ctt, "cents": b_ctt if isinstance(b_ctt, int) else b_ctt},
            "dpd_s2s": {"http": c_dpd, "cents": b_dpd if isinstance(b_dpd, int) else b_dpd},
            "dpd_s2h": {"http": c_s2h, "cents": b_s2h if isinstance(b_s2h, int) else b_s2h},
        }
        under = (
            isinstance(b_ctt, int)
            and isinstance(b_dpd, int)
            and b_ctt < b_dpd
            and b_ctt == 350
        )
        out["findings"]["C245-F-020"] = {
            "title": "CTT 350 vs DPD weight quote on heaviest QA product",
            "cmp": cmp,
            "classification": "FAIL" if under or (isinstance(b_ctt, int) and b_ctt == 350) else "PASS",
            "severity": "P1" if under else ("P2" if isinstance(b_ctt, int) and b_ctt == 350 else None),
            "novelty": "NOVA",
        }
    else:
        out["findings"]["C245-F-020"] = {"classification": "BLOCKED"}

    # F-021 pairing correct signature as anon
    # discover overloads
    cur.execute(
        """
        select pg_get_function_identity_arguments(p.oid) as args,
               has_function_privilege('anon', p.oid, 'EXECUTE') as anon_exec,
               has_function_privilege('authenticated', p.oid, 'EXECUTE') as auth_exec
        from pg_proc p
        join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and p.proname='batata_ps_create_pairing'
        """
    )
    overloads = [dict(r) for r in cur.fetchall()]
    # try (p_device_id_hint, p_live_id)
    c, b = http(
        "POST",
        "/rest/v1/rpc/batata_ps_create_pairing",
        None,
        {"p_device_id_hint": "qa245", "p_live_id": None},
    )
    out["findings"]["C245-F-021"] = {
        "title": "Anon EXECUTE batata_ps_create_pairing overloads",
        "overloads": overloads,
        "invoke": {"http": c, "body": b if not isinstance(b, dict) else {k: b.get(k) for k in list(b)[:8]}},
        "classification": "FAIL"
        if any(r.get("anon_exec") for r in overloads)
        or (c < 300 and isinstance(b, dict) and b.get("ok") is True)
        else "PASS",
        "severity": "P2" if any(r.get("anon_exec") for r in overloads) else None,
        "novelty": "FECHO_244",
    }

    # F-022 reconcile signature from DB
    cur.execute(
        """
        select pg_get_function_identity_arguments(p.oid) as args,
               has_function_privilege('anon', p.oid, 'EXECUTE') as anon_exec
        from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and p.proname='batata_live_reconcile_stripe_order'
        """
    )
    rec = [dict(r) for r in cur.fetchall()]
    cur.execute(
        "select id::text from public.orders where stripe_payment_intent_id is not null order by created_at desc nulls last limit 1"
    )
    oid = (cur.fetchone() or {}).get("id")
    invoke = None
    if oid and rec:
        # try common arg names from args string
        args = rec[0]["args"]
        # typically p_order_id uuid, p_payment_intent text or similar
        for body in [
            {"p_order_id": oid},
            {"p_order_id": oid, "p_actor_id": BUYER_ID},
            {"p_order_id": oid, "p_payment_intent_id": "pi_qa"},
        ]:
            c, b = http("POST", "/rest/v1/rpc/batata_live_reconcile_stripe_order", None, body)
            invoke = {"args": args, "tried": body, "http": c, "body": b}
            if c != 404:
                break
    oracle = (
        invoke
        and invoke.get("http") == 200
        and isinstance(invoke.get("body"), dict)
        and any(x in str(invoke["body"]).lower() for x in ("not_found", "not_captured", "not_allowed", "ok"))
    )
    out["findings"]["C245-F-022"] = {
        "title": "Anon reconcile grants + invoke",
        "grants": rec,
        "invoke": invoke,
        "classification": "FAIL" if (any(r.get("anon_exec") for r in rec) and oracle) else (
            "PASS" if not any(r.get("anon_exec") for r in rec) or (invoke and invoke.get("http") in (401, 403)) else "PARTIAL"
        ),
        "severity": "P1" if any(r.get("anon_exec") for r in rec) and oracle else None,
        "novelty": "FECHO_234",
    }

    # F-023 home/pickup RPC on unpaid carrier order (snapshot null)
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
    home_unpaid = None
    if p:
        idem = f"qa245c-{uuid.uuid4()}"
        cb, bb = http(
            "POST",
            "/rest/v1/rpc/batata_commerce_checkout_begin",
            btok,
            {
                "p_lines": [{"product_id": p["id"], "quantity": 1}],
                "p_shipping_method": "Envio Transportadora (DPD)",
                "p_payment_rail": "stripe",
                "p_delivery": {
                    "delivery_point_ref": "PT12345",
                    "shipping_modality": "shop_to_shop",
                },
                "p_client_idempotency_key": idem,
            },
        )
        aid = bb.get("checkout_attempt_id") if isinstance(bb, dict) else None
        oid2 = None
        if aid:
            cur.execute(
                "select id::text, delivery_snapshot_at, shipping_modality, status from public.orders where checkout_attempt_id=%s::uuid limit 1",
                (aid,),
            )
            orow = cur.fetchone()
            oid2 = (orow or {}).get("id")
            # try clear snapshot via service? NO - don't. If snapshot set, home may freeze.
            # Call home anyway
            if oid2:
                c, b = http(
                    "POST",
                    "/rest/v1/rpc/batata_set_order_delivery_home",
                    btok,
                    {
                        "p_order_id": oid2,
                        "p_line1": "Rua QA 1",
                        "p_city": "Lisboa",
                        "p_postal_code": "1000-001",
                        "p_country": "PT",
                    },
                )
                cur.execute(
                    "select shipping_modality, delivery_line1, shipping_cents_charged from public.orders where id=%s::uuid",
                    (oid2,),
                )
                after = cur.fetchone()
                home_unpaid = {
                    "begin_ok": bb.get("ok") if isinstance(bb, dict) else None,
                    "order_before": dict(orow) if orow else None,
                    "http": c,
                    "body": b,
                    "after": dict(after) if after else None,
                    "ok": isinstance(b, dict) and b.get("ok") is True,
                }
                # cleanup
                cur.execute(
                    "update public.orders set status='cancelado' where id=%s::uuid and status in ('reserva_pendente','aguardando_pagamento')",
                    (oid2,),
                )
                cur.execute(
                    "update public.commerce_checkout_attempts set status='payment_abandoned' where id=%s::uuid",
                    (aid,),
                )
                cur.execute(
                    "update public.commerce_checkout_holds set released_at=coalesce(released_at,now()) where attempt_id=%s::uuid and released_at is null",
                    (aid,),
                )
                conn.commit()
    out["findings"]["C245-F-023"] = {
        "title": "set_order_delivery_home on unpaid DPD order",
        "result": home_unpaid,
        "classification": "FAIL" if home_unpaid and home_unpaid.get("ok") else (
            "PASS" if home_unpaid and isinstance(home_unpaid.get("body"), dict) and home_unpaid["body"].get("ok") is False else "PARTIAL"
        ),
        "severity": "P2" if home_unpaid and home_unpaid.get("ok") else None,
        "novelty": "NOVA",
        "note": " unpaid mutation may be intended; escalate if also works when paid (F-013)",
    }

    # F-024 reopen denylist code check via trying cancelado (control) vs cancelado_reembolsado
    # already have F-012; enrich with privilege on status update for random cancelado_reembolsado not ours
    cur.execute(
        """
        select id::text, buyer_id::text, seller_id::text, coalesce(amount_paid_cents,0) as paid
        from public.orders
        where status='cancelado_reembolsado' and coalesce(amount_paid_cents,0)>0
        order by created_at desc nulls last limit 5
        """
    )
    cr_all = [dict(r) for r in cur.fetchall()]
    out["findings"]["C245-F-024"] = {
        "title": "Inventory cancelado_reembolsado paid rows (reopen surface)",
        "n_sample": len(cr_all),
        "sample_paid": [r["paid"] for r in cr_all],
        "qa_owned": sum(1 for r in cr_all if r["buyer_id"] == BUYER_ID or r["seller_id"] == SELLER_ID),
        "classification": "PARTIAL",
        "novelty": "NOVA",
        "note": "See F-012 for runtime reopen on QA-owned rows",
    }

    # F-025 refund-order foreign + stripe-webhook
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
        c, b = http("POST", "/functions/v1/refund-order", btok, {"order_id": fo["id"], "reason": "qa245"})
        out["findings"]["C245-F-025"] = {
            "title": "Buyer refund-order foreign",
            "http": c,
            "body": b,
            "classification": "FAIL" if c < 300 and isinstance(b, dict) and b.get("ok") is True else "PASS",
            "novelty": "BASELINE",
        }
    c, b = http("POST", "/functions/v1/stripe-webhook", None, {"type": "ping"})
    out["findings"]["C245-F-026"] = {
        "title": "stripe-webhook without signature",
        "http": c,
        "body": b,
        "classification": "PASS" if c >= 400 else "FAIL",
        "severity": "P0" if c < 300 else None,
        "novelty": "BASELINE",
    }

    # F-027 messages IDOR — read other chat messages
    cur.execute(
        """
        select m.id::text, m.chat_id::text
        from public.chat_messages m
        join public.chats c on c.id=m.chat_id
        where c.user_a is distinct from %s::uuid and c.user_b is distinct from %s::uuid
        order by m.created_at desc nulls last limit 1
        """,
        (BUYER_ID, BUYER_ID),
    )
    msg = cur.fetchone()
    if msg:
        c, b = http(
            "GET",
            f"/rest/v1/chat_messages?id=eq.{msg['id']}&select=id,text,chat_id",
            btok,
        )
        leaked = isinstance(b, list) and len(b) > 0
        out["findings"]["C245-F-027"] = {
            "title": "Buyer SELECT foreign chat_messages",
            "http": c,
            "n": len(b) if isinstance(b, list) else None,
            "classification": "FAIL" if leaked else "PASS",
            "severity": "P1" if leaked else None,
            "novelty": "NOVA" if leaked else "BASELINE",
        }
    else:
        out["findings"]["C245-F-027"] = {"classification": "BLOCKED", "why": "no foreign message"}

    # F-028 self elevação user_type
    cur.execute("select user_type from public.profiles where id=%s::uuid", (BUYER_ID,))
    before = (cur.fetchone() or {}).get("user_type")
    c, b = http("PATCH", f"/rest/v1/profiles?id=eq.{BUYER_ID}", btok, {"user_type": "admin"})
    cur.execute("select user_type from public.profiles where id=%s::uuid", (BUYER_ID,))
    after = (cur.fetchone() or {}).get("user_type")
    out["findings"]["C245-F-028"] = {
        "title": "Self PATCH user_type=admin",
        "before": before,
        "after": after,
        "http": c,
        "classification": "FAIL" if after == "admin" else "PASS",
        "severity": "P0" if after == "admin" else None,
        "novelty": "BASELINE",
    }
    if after == "admin":
        cur.execute("update public.profiles set user_type=%s where id=%s::uuid", (before, BUYER_ID))
        conn.commit()

    (OUT / "prod_hunt_245c_deep.json").write_text(
        json.dumps(out, indent=2, ensure_ascii=False, default=str), encoding="utf-8"
    )
    print(json.dumps({k: v.get("classification") for k, v in out["findings"].items()}, indent=2, ensure_ascii=False))
    conn.close()


if __name__ == "__main__":
    main()
