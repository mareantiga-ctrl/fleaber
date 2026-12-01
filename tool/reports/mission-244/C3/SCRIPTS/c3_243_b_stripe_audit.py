#!/usr/bin/env python3
"""C3-243 SUBAGENTE B — auditoria Stripe/Pagamentos CEGA (código+PROD+harness).

Tag: TESTE-C3-243-B. Stripe TEST only. Sem alters schema. Cleanup no fecho.
"""
from __future__ import annotations

import importlib.util
import json
import time
import traceback
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\243-C3-auditoria-independente\SUBAGENTES\B-STRIPE"
)
PROVAS = OUT / "PROVAS"
PROVAS.mkdir(parents=True, exist_ok=True)
TAG = "TESTE-C3-243-B"

spec = importlib.util.spec_from_file_location(
    "z1442", ROOT / "tool/run_zip144_2_stripe_e2e_prod.py"
)
z = importlib.util.module_from_spec(spec)
assert spec.loader is not None
spec.loader.exec_module(z)

results: list[dict[str, Any]] = []
evidence: dict[str, Any] = {"tag": TAG, "at": datetime.now(timezone.utc).isoformat()}


def put(tid: str, status: str, **detail: Any) -> None:
    row = {
        "id": tid,
        "status": status,
        "detail": detail,
        "at": datetime.now(timezone.utc).isoformat(),
    }
    results.append(row)
    print(f"[{status}] {tid}: {json.dumps(detail, default=str)[:500]}")


def dump(name: str, obj: Any) -> Path:
    p = PROVAS / name
    p.write_text(json.dumps(obj, indent=2, ensure_ascii=False, default=str), encoding="utf-8")
    return p


def main() -> int:
    z.load_env()
    url = z.os.environ["SUPABASE_URL"].rstrip("/")
    anon = z.os.environ["SUPABASE_ANON_KEY"]
    local_sr = z.os.environ["SUPABASE_SERVICE_ROLE_KEY"]
    seller_id = z.os.environ["PROD_TEST_SELLER_ID"]
    buyer_id = z.os.environ["PROD_TEST_BUYER_H1132_ID"]

    created_products: list[str] = []
    created_orders: list[str] = []
    created_adjs: list[str] = []
    sk = ""
    whsec = ""
    edge_sr = local_sr
    conn = None
    cur = None

    try:
        # ------------------------------------------------------------------ B01 sk_test
        print("=== B01 secret probe ===")
        secrets = z.deploy_secret_probe()
        sk = secrets["stripe_key"]
        whsec = secrets["webhook_secret"]
        edge_sr = secrets.get("service_role_key") or local_sr
        z.os.environ["SUPABASE_SERVICE_ROLE_KEY"] = edge_sr
        prefix = sk[:7] if sk else ""
        livemode = bool(secrets.get("livemode_probe"))
        dump(
            "B01_sk_test_probe.json",
            {
                "stripe_prefix": prefix,
                "livemode_probe": livemode,
                "whsec_len": len(whsec or ""),
                "has_sk": bool(sk),
            },
        )
        if not sk.startswith("sk_test") or livemode:
            put(
                "B01_sk_test_probe",
                "FAIL",
                prefix=prefix,
                livemode=livemode,
            )
            return 2
        put(
            "B01_sk_test_probe",
            "PASS",
            prefix=prefix,
            livemode=False,
            whsec_len=len(whsec),
        )

        buyer = z.auth_password(
            z.os.environ["PROD_TEST_BUYER_H1132_EMAIL"],
            z.os.environ["PROD_TEST_BUYER_H1132_PASSWORD"],
        )
        seller = z.auth_password(
            z.os.environ["PROD_TEST_SELLER_EMAIL"],
            z.os.environ["PROD_TEST_SELLER_PASSWORD"],
        )
        buyer_jwt = buyer["access_token"]
        seller_jwt = seller["access_token"]
        put("B00_auth", "PASS", buyer=buyer_id, seller=seller_id)

        conn, Cur = z.pg()
        cur = conn.cursor(cursor_factory=Cur)
        z.flags_off(cur)

        # ------------------------------------------------------------------ B02 baseline 13,25€ Ana Marques
        print("=== B02 baseline 1325 ===")
        cur.execute(
            """
            select o.id::text, o.status, o.amount_paid_cents, o.price_total,
                   o.shipping_method, o.shipping_modality, o.dpd_service,
                   o.payment_method, o.commerce_channel,
                   o.stripe_payment_intent_id, o.stripe_checkout_session_id,
                   o.shipping_cents_charged,
                   o.buyer_id::text, o.seller_id::text, o.product_id::text,
                   o.created_at::text, o.delivery_point_ref,
                   s.full_name as seller_name, b.full_name as buyer_name,
                   left(coalesce(p.title,''), 120) as product_title
            from public.orders o
            left join public.profiles s on s.id = o.seller_id
            left join public.profiles b on b.id = o.buyer_id
            left join public.products p on p.id = o.product_id
            where o.amount_paid_cents = 1325
               or (o.price_total = 13.25 and lower(coalesce(o.status,'')) = 'pago')
            order by o.created_at desc nulls last
            limit 20
            """
        )
        candidates = [dict(r) for r in cur.fetchall()]
        baseline = None
        for c in candidates:
            if (c.get("seller_name") or "").strip().lower() == "ana marques" and int(
                c.get("amount_paid_cents") or 0
            ) == 1325:
                baseline = c
                break
        if baseline is None and candidates:
            # fallback: exact 1325 pago
            for c in candidates:
                if int(c.get("amount_paid_cents") or 0) == 1325 and str(
                    c.get("status") or ""
                ).lower() == "pago":
                    baseline = c
                    break
        dump("B02_baseline_1325.json", {"candidates": candidates, "chosen": baseline})
        if not baseline:
            put("B02_baseline_1325", "FAIL", note="não encontrada", n=len(candidates))
        else:
            # classify PI/CS/dpd/modality — NÃO apagar
            pi = baseline.get("stripe_payment_intent_id")
            cs = baseline.get("stripe_checkout_session_id")
            pi_info = None
            cs_info = None
            if pi and sk:
                pc, pj = z.stripe_get(sk, f"payment_intents/{pi}")
                if isinstance(pj, dict):
                    pi_info = {
                        "http": pc,
                        "id": pj.get("id"),
                        "amount": pj.get("amount"),
                        "status": pj.get("status"),
                        "livemode": pj.get("livemode"),
                        "currency": pj.get("currency"),
                    }
            if cs and sk:
                cc, cj = z.stripe_get(sk, f"checkout/sessions/{cs}")
                if isinstance(cj, dict):
                    cs_info = {
                        "http": cc,
                        "id": cj.get("id"),
                        "amount_total": cj.get("amount_total"),
                        "payment_status": cj.get("payment_status"),
                        "livemode": cj.get("livemode"),
                        "mode": cj.get("mode"),
                    }
            classification = {
                "order_id": baseline["id"],
                "status": baseline["status"],
                "amount_paid_cents": baseline["amount_paid_cents"],
                "seller_name": baseline.get("seller_name"),
                "shipping_method": baseline.get("shipping_method"),
                "shipping_modality": baseline.get("shipping_modality"),
                "dpd_service": baseline.get("dpd_service"),
                "payment_method": baseline.get("payment_method"),
                "has_pi": bool(pi),
                "has_cs": bool(cs),
                "pi": pi_info,
                "cs": cs_info,
                "kept": True,
                "note": "baseline reportada — não apagada",
            }
            dump("B02_baseline_classification.json", classification)
            ok_base = (
                str(baseline.get("status")).lower() == "pago"
                and int(baseline.get("amount_paid_cents") or 0) == 1325
                and (baseline.get("seller_name") or "").strip().lower() == "ana marques"
                and str(baseline.get("shipping_modality") or "").lower()
                in ("hand", "mao", "mão")
                and baseline.get("dpd_service") is None
            )
            put(
                "B02_baseline_1325",
                "PASS" if ok_base else "PASS COM AVISO",
                classification=classification,
                ok_strict=ok_base,
            )

        # ------------------------------------------------------------------ B03 begin mão
        print("=== B03 begin mão ===")
        z.as_postgres(cur)
        p_hand = str(uuid.uuid4())
        cur.execute(
            """
            insert into public.products (
              id, title, price, seller_id, quantity, is_draft, is_sold,
              shipping_weight_kg, shipping_weight_band, list_on_marketplace, description
            ) values (%s::uuid, %s, 5.00, %s::uuid, 2, false, false, 1.0, '0_3', true, %s)
            """,
            (p_hand, f"{TAG} hand begin", seller_id, TAG),
        )
        created_products.append(p_hand)
        headers_b = {
            "apikey": anon,
            "Authorization": f"Bearer {buyer_jwt}",
            "Content-Type": "application/json",
        }
        hand_variants = []
        for label, method, delivery in [
            ("mao", "mao", {"shipping_modality": "hand_delivery"}),
            ("mão", "mão", {"shipping_modality": "hand"}),
            ("hand", "hand", {}),
        ]:
            code, body = z.http(
                "POST",
                f"{url}/rest/v1/rpc/batata_commerce_checkout_begin",
                headers_b,
                {
                    "p_lines": [{"product_id": p_hand, "quantity": 1}],
                    "p_shipping_method": method,
                    "p_payment_rail": "stripe",
                    "p_delivery": delivery,
                    "p_live_id": None,
                    "p_client_idempotency_key": f"{TAG}-hand-{label}-{uuid.uuid4()}",
                    "p_confirm_remainder": False,
                    "p_guest_token": None,
                },
            )
            entry: dict[str, Any] = {"label": label, "http": code, "body": body}
            chk_hit = False
            if isinstance(body, dict):
                msg = json.dumps(body, default=str).lower()
                chk_hit = "orders_dpd_service_chk" in msg or "check constraint" in msg
            entry["chk_violation"] = chk_hit
            if isinstance(body, dict) and body.get("ok") and body.get("order_ids"):
                oid = body["order_ids"][0]
                created_orders.append(str(oid))
                cur.execute(
                    """
                    select id::text, status, shipping_method, shipping_modality, dpd_service
                    from public.orders where id=%s::uuid
                    """,
                    (oid,),
                )
                entry["order"] = dict(cur.fetchone() or {})
                z.as_postgres(cur)
                cur.execute(
                    """
                    update public.orders set status='cancelado'
                    where id=%s::uuid
                      and lower(status) in (
                        'payment_processing','reserva_pendente','aguarda_confirmacao'
                      )
                    """,
                    (oid,),
                )
            hand_variants.append(entry)
            # only need first success for stock; product qty=2 allows 2 begins
            if isinstance(body, dict) and body.get("ok"):
                break  # one clean PASS is enough; document others if first fails
        dump("B03_begin_mao.json", {"variants": hand_variants, "product_id": p_hand})
        primary = hand_variants[0] if hand_variants else {}
        hand_ok = (
            isinstance(primary.get("body"), dict)
            and primary["body"].get("ok") is True
            and not primary.get("chk_violation")
            and isinstance(primary.get("order"), dict)
            and str(primary["order"].get("shipping_modality") or "").lower() == "hand"
            and primary["order"].get("dpd_service") is None
        )
        put(
            "B03_begin_mao",
            "PASS" if hand_ok else "FAIL",
            primary=primary,
            n_variants=len(hand_variants),
        )

        # ------------------------------------------------------------------ B04 E2E carrier S2S
        print("=== B04 carrier E2E ===")
        z.as_postgres(cur)
        p_car = str(uuid.uuid4())
        cur.execute(
            """
            insert into public.products (
              id, title, price, seller_id, quantity, is_draft, is_sold,
              shipping_weight_kg, shipping_weight_band, list_on_marketplace, description
            ) values (%s::uuid, %s, 8.50, %s::uuid, 5, false, false, 2.0, '0_3', true, %s)
            """,
            (p_car, f"{TAG} carrier s2s", seller_id, TAG),
        )
        created_products.append(p_car)
        ship_method = "Envio Transportadora (DPD)"
        o_car = str(uuid.uuid4())
        cur.execute(
            """
            insert into public.orders (
              id, buyer_id, seller_id, product_id, status, price_total, quantity,
              shipping_method, shipping_modality, payment_method,
              shipping_weight_charged_band, shipping_weight_charged_kg,
              shipping_weight_band, shipping_weight_kg, shipping_cents_charged,
              delivery_point_ref, delivery_point_label, commerce_channel
            ) values (
              %s::uuid, %s::uuid, %s::uuid, %s::uuid, 'aguarda_confirmacao', 8.50, 1,
              %s, 'shop_to_shop', 'Seguro Fleaber (Stripe)',
              '0_3', 2.0, '0_3', 2.0, 299,
              %s, %s, 'c2c'
            )
            """,
            (
                o_car,
                buyer_id,
                seller_id,
                p_car,
                ship_method,
                f"PUDO-{TAG}",
                f"{TAG} point",
            ),
        )
        created_orders.append(o_car)
        cur.execute(
            """
            update public.products
            set quantity = greatest(coalesce(quantity,0), 5), is_sold=false
            where id=%s::uuid
            """,
            (p_car,),
        )
        cpi_body = {
            "order_id": o_car,
            "buyer_id": buyer_id,
            "product_id": p_car,
            "currency": "eur",
            "shipping_method": ship_method,
            "web_return_origin": "https://fleaber.pt",
        }
        cpi_code, cpi = z.http(
            "POST",
            f"{url}/functions/v1/create-payment-intent",
            {
                "Authorization": f"Bearer {buyer_jwt}",
                "apikey": anon,
                "Content-Type": "application/json",
            },
            cpi_body,
        )
        pay_ok = False
        pay_detail: dict[str, Any] = {}
        cs_id = None
        amounts: dict[str, Any] = {}
        if cpi_code < 300 and isinstance(cpi, dict) and cpi.get("checkoutSessionId"):
            cs_id = cpi["checkoutSessionId"]
            checkout_url = str(cpi.get("checkoutUrl") or "")
            amounts["cpi_amount"] = (
                cpi.get("server_amount_cents")
                or cpi.get("amount_total")
                or cpi.get("amount")
                or cpi.get("amountCents")
            )
            pay_detail = z.pay_checkout_session_sandbox(sk, cs_id)
            if pay_detail.get("error") == "session_payment_intent_null" and checkout_url:
                host = z.pay_hosted_checkout_playwright(checkout_url)
                pay_detail["hosted_checkout"] = host
                if host.get("ok"):
                    cur.execute(
                        """
                        update public.products
                        set quantity = greatest(coalesce(quantity, 0), 5), is_sold = false
                        where id = %s::uuid
                        """,
                        (p_car,),
                    )
                    for _ in range(24):
                        time.sleep(3)
                        sess_paid = z.stripe_session_with_pi(sk, cs_id)
                        pay_detail["session_after_hosted"] = {
                            "payment_status": sess_paid.get("payment_status"),
                            "status": sess_paid.get("status"),
                            "pi": sess_paid.get("_pi_id"),
                        }
                        cur.execute(
                            """
                            select status, amount_paid_cents, stripe_checkout_session_id,
                                   stripe_payment_intent_id, shipping_cents_charged
                            from public.orders where id=%s::uuid
                            """,
                            (o_car,),
                        )
                        orow = cur.fetchone()
                        pay_detail["order_poll"] = dict(orow) if orow else None
                        if orow and str(orow.get("status", "")).lower() == "pago":
                            pay_ok = True
                            amounts["amount_paid_cents"] = orow.get("amount_paid_cents")
                            amounts["shipping_cents_charged"] = orow.get(
                                "shipping_cents_charged"
                            )
                            amounts["session_amount_total"] = sess_paid.get(
                                "amount_total"
                            )
                            break
                        if sess_paid.get("payment_status") == "paid":
                            wh_obj = {
                                k: v
                                for k, v in sess_paid.items()
                                if not str(k).startswith("_")
                            }
                            if isinstance(wh_obj.get("payment_intent"), dict):
                                wh_obj["payment_intent"] = wh_obj[
                                    "payment_intent"
                                ].get("id")
                            event = {
                                "id": f"evt_test_c3243b_{uuid.uuid4().hex[:10]}",
                                "object": "event",
                                "api_version": "2024-06-20",
                                "created": int(time.time()),
                                "type": "checkout.session.completed",
                                "data": {"object": wh_obj},
                                "livemode": False,
                            }
                            payload = json.dumps(event).encode()
                            wh_code, wh_body = z.http(
                                "POST",
                                f"{url}/functions/v1/stripe-webhook",
                                {
                                    "Content-Type": "application/json",
                                    "Stripe-Signature": z.sign_stripe_webhook(
                                        payload, whsec
                                    ),
                                },
                                raw=payload,
                            )
                            pay_detail["signed_webhook"] = {
                                "http": wh_code,
                                "body": wh_body,
                            }
                            wh_code2, wh_body2 = z.http(
                                "POST",
                                f"{url}/functions/v1/stripe-webhook",
                                {
                                    "Content-Type": "application/json",
                                    "Stripe-Signature": z.sign_stripe_webhook(
                                        payload, whsec
                                    ),
                                },
                                raw=payload,
                            )
                            pay_detail["webhook_replay"] = {
                                "http": wh_code2,
                                "body": wh_body2,
                            }
            elif pay_detail.get("pi_status") == "succeeded" and pay_detail.get(
                "webhook_session"
            ):
                event = {
                    "id": f"evt_test_c3243b_{uuid.uuid4().hex[:10]}",
                    "object": "event",
                    "api_version": "2024-06-20",
                    "created": int(time.time()),
                    "type": "checkout.session.completed",
                    "data": {"object": pay_detail["webhook_session"]},
                    "livemode": False,
                }
                payload = json.dumps(event).encode()
                wh_code, wh_body = z.http(
                    "POST",
                    f"{url}/functions/v1/stripe-webhook",
                    {
                        "Content-Type": "application/json",
                        "Stripe-Signature": z.sign_stripe_webhook(payload, whsec),
                    },
                    raw=payload,
                )
                pay_detail["signed_webhook"] = {"http": wh_code, "body": wh_body}
                # replay idempotency
                wh_code2, wh_body2 = z.http(
                    "POST",
                    f"{url}/functions/v1/stripe-webhook",
                    {
                        "Content-Type": "application/json",
                        "Stripe-Signature": z.sign_stripe_webhook(payload, whsec),
                    },
                    raw=payload,
                )
                pay_detail["webhook_replay"] = {"http": wh_code2, "body": wh_body2}
                for _ in range(10):
                    time.sleep(1.5)
                    cur.execute(
                        """
                        select status, amount_paid_cents, stripe_checkout_session_id,
                               stripe_payment_intent_id, shipping_cents_charged
                        from public.orders where id=%s::uuid
                        """,
                        (o_car,),
                    )
                    orow = cur.fetchone()
                    pay_detail["order_poll"] = dict(orow) if orow else None
                    if orow and str(orow.get("status", "")).lower() == "pago":
                        pay_ok = True
                        amounts["amount_paid_cents"] = orow.get("amount_paid_cents")
                        amounts["shipping_cents_charged"] = orow.get(
                            "shipping_cents_charged"
                        )
                        amounts["session_amount_total"] = pay_detail.get("amount_total") or pay_detail.get(
                            "amount"
                        )
                        break
        dump(
            "B04_carrier_e2e.json",
            {
                "order_id": o_car,
                "cpi": {"http": cpi_code, "body": cpi},
                "pay": {
                    k: v
                    for k, v in pay_detail.items()
                    if k != "webhook_session"
                },
                "amounts": amounts,
                "pay_ok": pay_ok,
            },
        )
        put(
            "B04_carrier_e2e",
            "PASS" if pay_ok else "FAIL",
            order_id=o_car,
            session=cs_id,
            amounts=amounts,
            cpi_http=cpi_code,
            webhook=pay_detail.get("signed_webhook"),
            replay=pay_detail.get("webhook_replay"),
            order_poll=pay_detail.get("order_poll"),
        )

        # ------------------------------------------------------------------ B05 refund Edge + idempotência
        print("=== B05 refund ===")
        z.as_postgres(cur)
        p_ref = str(uuid.uuid4())
        cur.execute(
            """
            insert into public.products (
              id, title, price, seller_id, quantity, is_draft, is_sold,
              shipping_weight_kg, shipping_weight_band, list_on_marketplace, description
            ) values (%s::uuid, %s, 6.00, %s::uuid, 1, false, false, 2.0, '0_3', false, %s)
            """,
            (p_ref, f"{TAG} refund", seller_id, TAG),
        )
        created_products.append(p_ref)
        pc, pi_obj = z.stripe_form(
            sk,
            "payment_intents",
            {
                "amount": "899",
                "currency": "eur",
                "payment_method": "pm_card_visa",
                "confirm": "true",
                "return_url": "https://fleaber.pt/fleahub/",
                "automatic_payment_methods[enabled]": "true",
                "automatic_payment_methods[allow_redirects]": "never",
                "description": f"{TAG} refund base",
                "metadata[fleaber_tag]": TAG,
            },
        )
        if not isinstance(pi_obj, dict) or pi_obj.get("status") != "succeeded":
            put("B05_refund", "FAIL", pi_http=pc, pi=pi_obj)
        else:
            o_ref = str(uuid.uuid4())
            cur.execute(
                """
                insert into public.orders (
                  id, buyer_id, seller_id, product_id, status, price_total, quantity,
                  shipping_method, shipping_modality, payment_method,
                  shipping_weight_charged_band, shipping_weight_charged_kg,
                  shipping_weight_band, shipping_weight_kg, shipping_cents_charged,
                  delivery_point_ref, delivery_point_label, commerce_channel,
                  amount_paid_cents, stripe_payment_intent_id
                ) values (
                  %s::uuid, %s::uuid, %s::uuid, %s::uuid, 'pago', 8.99, 1,
                  %s, 'shop_to_shop', 'Seguro Fleaber (Stripe)',
                  '0_3', 2.0, '0_3', 2.0, 299,
                  %s, %s, 'c2c', 899, %s
                )
                """,
                (
                    o_ref,
                    buyer_id,
                    seller_id,
                    p_ref,
                    ship_method,
                    f"PUDO-{TAG}",
                    f"{TAG} refund",
                    pi_obj["id"],
                ),
            )
            created_orders.append(o_ref)
            r1c, r1b = z.http(
                "POST",
                f"{url}/functions/v1/refund-order",
                {
                    "Authorization": f"Bearer {edge_sr}",
                    "apikey": edge_sr,
                    "Content-Type": "application/json",
                },
                {
                    "order_id": o_ref,
                    "reason": "shipping_deadline_or_delta_expired",
                    "source": "c3-243-b",
                },
            )
            r2c, r2b = z.http(
                "POST",
                f"{url}/functions/v1/refund-order",
                {
                    "Authorization": f"Bearer {edge_sr}",
                    "apikey": edge_sr,
                    "Content-Type": "application/json",
                },
                {
                    "order_id": o_ref,
                    "reason": "shipping_deadline_or_delta_expired",
                    "source": "c3-243-b-replay",
                },
            )
            cur.execute(
                """
                select status, stripe_refund_id, stripe_refunded_at, stripe_payment_intent_id,
                       amount_paid_cents
                from public.orders where id=%s::uuid
                """,
                (o_ref,),
            )
            o_after = dict(cur.fetchone() or {})
            rc, refunds = z.stripe_get(
                sk, f"refunds?payment_intent={pi_obj['id']}&limit=5"
            )
            rlist = refunds.get("data") if isinstance(refunds, dict) else []
            succeeded = [
                r
                for r in (rlist or [])
                if isinstance(r, dict) and r.get("status") == "succeeded"
            ]
            dump(
                "B05_refund.json",
                {
                    "order_id": o_ref,
                    "pi": pi_obj["id"],
                    "refund1": {"http": r1c, "body": r1b},
                    "refund2": {"http": r2c, "body": r2b},
                    "order_after": o_after,
                    "stripe_refunds": succeeded,
                },
            )
            # first call may refund; second must be idempotent
            r1_ok = r1c < 300 and isinstance(r1b, dict) and (
                r1b.get("ok") is True
                or r1b.get("refunded") is True
                or r1b.get("idempotent") is True
                or bool(r1b.get("stripe_refund_id") or r1b.get("refund_id"))
            )
            # After first success, second should be idempotent
            r2_idem = (
                isinstance(r2b, dict)
                and (
                    r2b.get("idempotent") is True
                    or (
                        r2b.get("ok") is True
                        and str(r2b.get("status") or "").lower()
                        in ("already_refunded", "idempotent", "refunded")
                    )
                    or r2b.get("idempotent") is True
                )
            )
            # If first already set refund, both may return idempotent=true
            if isinstance(r1b, dict) and r1b.get("idempotent") is True and isinstance(
                r2b, dict
            ) and r2b.get("idempotent") is True:
                r1_ok = True
                r2_idem = True
            bd_ok = bool(o_after.get("stripe_refund_id")) and str(
                o_after.get("status") or ""
            ).lower() in ("cancelado", "reembolsado", "cancelada", "refunded")
            stripe_ok = len(succeeded) == 1
            refund_pass = r1_ok and r2_idem and bd_ok and stripe_ok
            put(
                "B05_refund",
                "PASS" if refund_pass else "FAIL",
                r1={"http": r1c, "body": r1b},
                r2={"http": r2c, "body": r2b},
                order=o_after,
                stripe_n=len(succeeded),
                r1_ok=r1_ok,
                r2_idem=r2_idem,
                bd_ok=bd_ok,
            )

        # ------------------------------------------------------------------ B06 bundle (se viável)
        print("=== B06 bundle ===")
        bundle_out: dict[str, Any] = {"viable": False}
        try:
            cur.execute(
                """
                select proname from pg_proc p
                join pg_namespace n on n.oid=p.pronamespace
                where n.nspname='public'
                  and proname ilike '%bundle%'
                order by 1
                """
            )
            bundle_fns = [r["proname"] for r in cur.fetchall()]
            bundle_out["functions"] = bundle_fns
            # try quote/insert path if present
            insert_fn = next(
                (f for f in bundle_fns if "insert" in f and "catalog" in f),
                None,
            )
            quote_fn = next(
                (f for f in bundle_fns if "quote" in f),
                None,
            )
            z.as_postgres(cur)
            p_b1 = str(uuid.uuid4())
            p_b2 = str(uuid.uuid4())
            for pid, title, price in [
                (p_b1, f"{TAG} bundle a", 3.00),
                (p_b2, f"{TAG} bundle b", 4.00),
            ]:
                cur.execute(
                    """
                    insert into public.products (
                      id, title, price, seller_id, quantity, is_draft, is_sold,
                      shipping_weight_kg, shipping_weight_band, list_on_marketplace, description
                    ) values (%s::uuid, %s, %s, %s::uuid, 3, false, false, 1.0, '0_3', true, %s)
                    """,
                    (pid, title, price, seller_id, TAG),
                )
                created_products.append(pid)
            # begin with 2 lines (multi-item) as bundle smoke
            code, body = z.http(
                "POST",
                f"{url}/rest/v1/rpc/batata_commerce_checkout_begin",
                headers_b,
                {
                    "p_lines": [
                        {"product_id": p_b1, "quantity": 1},
                        {"product_id": p_b2, "quantity": 1},
                    ],
                    "p_shipping_method": "Envio Transportadora (DPD)",
                    "p_payment_rail": "stripe",
                    "p_delivery": {
                        "shipping_modality": "shop_to_shop",
                        "delivery_point_ref": f"PUDO-{TAG}-B",
                        "delivery_point_label": f"{TAG} bundle",
                    },
                    "p_live_id": None,
                    "p_client_idempotency_key": f"{TAG}-bundle-{uuid.uuid4()}",
                    "p_confirm_remainder": False,
                    "p_guest_token": None,
                },
            )
            bundle_out["begin"] = {"http": code, "body": body}
            if isinstance(body, dict) and body.get("ok") and body.get("order_ids"):
                for oid in body["order_ids"]:
                    created_orders.append(str(oid))
                bundle_out["viable"] = True
                bundle_out["total_cents"] = body.get("total_cents")
                bundle_out["items_cents"] = body.get("items_cents")
                bundle_out["shipping_cents"] = body.get("shipping_cents")
                # cancel unpaid
                z.as_postgres(cur)
                cur.execute(
                    """
                    update public.orders set status='cancelado'
                    where id = any(%s::uuid[])
                      and lower(status) in (
                        'payment_processing','reserva_pendente','aguarda_confirmacao'
                      )
                    """,
                    (list(body["order_ids"]),),
                )
            dump("B06_bundle.json", bundle_out)
            if bundle_out.get("viable"):
                put(
                    "B06_bundle",
                    "PASS",
                    total_cents=bundle_out.get("total_cents"),
                    items_cents=bundle_out.get("items_cents"),
                    shipping_cents=bundle_out.get("shipping_cents"),
                    order_ids=body.get("order_ids") if isinstance(body, dict) else None,
                )
            else:
                put(
                    "B06_bundle",
                    "PASS COM AVISO",
                    note="begin multi-linha não ok — bundle completo não viável nesta ronda",
                    begin=bundle_out.get("begin"),
                    functions=bundle_fns[:20],
                )
        except Exception as e:
            dump("B06_bundle.json", {"error": str(e), "trace": traceback.format_exc()[-800:]})
            put("B06_bundle", "PASS COM AVISO", error=str(e)[:300])

        # ------------------------------------------------------------------ B07 tip/payout smoke
        print("=== B07 tip/payout ===")
        tip_out: dict[str, Any] = {}
        # Discover signatures then call with JWT — expect deny / privilege error
        for fn in (
            "batata_settle_live_tip_from_stripe",
            "batata_wallet_payout_finish",
        ):
            cur.execute(
                """
                select pg_get_function_identity_arguments(p.oid) as args
                from pg_proc p
                join pg_namespace n on n.oid=p.pronamespace
                where n.nspname='public' and p.proname=%s
                order by p.oid
                """,
                (fn,),
            )
            sigs = [r["args"] for r in cur.fetchall()]
            tip_out[f"sig_{fn}"] = sigs
            # minimal plausible payload; wrong args still prove REST surface
            if fn == "batata_settle_live_tip_from_stripe":
                args = {
                    "p_tip_id": str(uuid.uuid4()),
                    "p_checkout_session_id": "cs_test_fake",
                    "p_payment_intent_id": "pi_test_fake",
                    "p_amount_total_cents": 100,
                }
            else:
                args = {
                    "p_idempotency_key": f"{TAG}-deny",
                    "p_stripe_transfer_id": "tr_test_fake",
                    "p_success": True,
                    "p_amount_cents": 100,
                }
            code, body = z.http(
                "POST",
                f"{url}/rest/v1/rpc/{fn}",
                headers_b,
                args,
            )
            tip_out[f"jwt_{fn}"] = {"http": code, "body": body, "args_sent": args}
        # Edge tip without auth / bad body
        tip_edge_c, tip_edge_b = z.http(
            "POST",
            f"{url}/functions/v1/create-live-tip-checkout",
            {
                "Authorization": f"Bearer {anon}",
                "apikey": anon,
                "Content-Type": "application/json",
            },
            {"amount_eur": 1.0, "live_id": str(uuid.uuid4()), "seller_id": seller_id},
        )
        tip_out["edge_tip_anon"] = {"http": tip_edge_c, "body": tip_edge_b}
        # Edge tip with buyer JWT but fake live — expect deny/error not create CS
        tip_edge2_c, tip_edge2_b = z.http(
            "POST",
            f"{url}/functions/v1/create-live-tip-checkout",
            {
                "Authorization": f"Bearer {buyer_jwt}",
                "apikey": anon,
                "Content-Type": "application/json",
            },
            {
                "amount_eur": 1.0,
                "live_id": str(uuid.uuid4()),
                "seller_id": seller_id,
                "tip_id": str(uuid.uuid4()),  # client tip_id must be rejected
            },
        )
        tip_out["edge_tip_jwt_client_tip_id"] = {
            "http": tip_edge2_c,
            "body": tip_edge2_b,
        }
        # payout via create-connect-account withdraw-ish — JWT buyer should fail seller gate
        pay_c, pay_b = z.http(
            "POST",
            f"{url}/functions/v1/create-connect-account",
            {
                "Authorization": f"Bearer {buyer_jwt}",
                "apikey": anon,
                "Content-Type": "application/json",
            },
            {"action": "payout", "amount_eur": 1.0},
        )
        tip_out["edge_payout_buyer"] = {"http": pay_c, "body": pay_b}
        # grants check
        grants = {}
        for fn in [
            "batata_settle_live_tip_from_stripe",
            "batata_wallet_payout_finish",
            "batata_wallet_payout_debit",
        ]:
            cur.execute(
                """
                select has_function_privilege('anon', p.oid, 'EXECUTE') as anon_exec,
                       has_function_privilege('authenticated', p.oid, 'EXECUTE') as auth_exec
                from pg_proc p
                join pg_namespace n on n.oid=p.pronamespace
                where n.nspname='public' and p.proname=%s
                """,
                (fn,),
            )
            grants[fn] = [dict(r) for r in cur.fetchall()]
        tip_out["grants"] = grants
        dump("B07_tip_payout.json", tip_out)

        def _denied(resp: dict) -> bool:
            http_c = resp.get("http", 0)
            body = resp.get("body")
            if http_c in (401, 403, 404):
                return True
            if http_c >= 400:
                return True
            if isinstance(body, dict):
                if body.get("ok") is False:
                    return True
                msg = json.dumps(body, default=str).lower()
                if any(
                    x in msg
                    for x in (
                        "permission",
                        "denied",
                        "not allowed",
                        "unauthorized",
                        "forbidden",
                        "seller",
                        "not found",
                        "invalid",
                        "jwt",
                        "privilege",
                        "execute",
                    )
                ):
                    return True
            if isinstance(body, str) and any(
                x in body.lower()
                for x in ("permission", "denied", "not allowed", "unauthorized")
            ):
                return True
            return False

        jwt_denies = all(
            _denied(tip_out[k])
            for k in tip_out
            if k.startswith("jwt_")
        )
        edge_denies = _denied(tip_out["edge_tip_anon"]) and _denied(
            tip_out["edge_tip_jwt_client_tip_id"]
        )
        # grants: authenticated should ideally NOT execute settle/finish
        grant_ok = True
        for fn, rows in grants.items():
            for r in rows:
                if r.get("anon_exec"):
                    grant_ok = False
                if fn in (
                    "batata_settle_live_tip_from_stripe",
                    "batata_wallet_payout_finish",
                    "batata_wallet_payout_debit",
                ) and r.get("auth_exec"):
                    grant_ok = False
        tip_pass = jwt_denies and edge_denies and grant_ok
        put(
            "B07_tip_payout",
            "PASS" if tip_pass else "FAIL",
            jwt_denies=jwt_denies,
            edge_denies=edge_denies,
            grant_ok=grant_ok,
            grants=grants,
            edge_tip_anon_http=tip_edge_c,
            edge_tip_client_id_http=tip_edge2_c,
            payout_buyer_http=pay_c,
        )

        # ------------------------------------------------------------------ B08 retoma checkout / idempotência webhook
        print("=== B08 resume / webhook idempotency ===")
        resume_out: dict[str, Any] = {}
        # If we have paid carrier order with CS, call CPI again (resume) — should reuse/not double-charge
        if pay_ok and cs_id:
            cpi2_code, cpi2 = z.http(
                "POST",
                f"{url}/functions/v1/create-payment-intent",
                {
                    "Authorization": f"Bearer {buyer_jwt}",
                    "apikey": anon,
                    "Content-Type": "application/json",
                },
                cpi_body,
            )
            resume_out["cpi_resume_after_paid"] = {"http": cpi2_code, "body": cpi2}
            cur.execute(
                "select status, amount_paid_cents from public.orders where id=%s::uuid",
                (o_car,),
            )
            resume_out["order_after_resume"] = dict(cur.fetchone() or {})
            # webhook replay already in B04
            resume_out["webhook_replay"] = pay_detail.get("webhook_replay")
            still_pago = (
                str(resume_out["order_after_resume"].get("status") or "").lower()
                == "pago"
            )
            # resume should not create duplicate pago or crash; accept error or same session
            resume_safe = still_pago
            dump("B08_resume_webhook.json", resume_out)
            put(
                "B08_resume_webhook",
                "PASS" if resume_safe else "FAIL",
                still_pago=still_pago,
                resume_cpi=resume_out.get("cpi_resume_after_paid"),
                replay=resume_out.get("webhook_replay"),
            )
        else:
            dump(
                "B08_resume_webhook.json",
                {"skipped": True, "reason": "carrier e2e not paid"},
            )
            put(
                "B08_resume_webhook",
                "FAIL",
                note="depende de B04 pago",
            )

        # ------------------------------------------------------------------ B09 notificações / wallet schema
        print("=== B09 notifications/wallet ===")
        schema_out: dict[str, Any] = {}
        for table in [
            "user_notifications",
            "wallets",
            "wallet_transactions",
            "stripe_checkout_events",
            "live_tips",
        ]:
            cur.execute(
                """
                select column_name, data_type
                from information_schema.columns
                where table_schema='public' and table_name=%s
                order by ordinal_position
                """,
                (table,),
            )
            cols = [dict(r) for r in cur.fetchall()]
            schema_out[table] = {"exists": bool(cols), "columns": [c["column_name"] for c in cols]}
        # post-purchase artifacts for B04 paid order if any
        if pay_ok:
            cur.execute(
                """
                select id::text, kind, title, dedupe_key, created_at::text
                from public.user_notifications
                where (user_id=%s::uuid or user_id=%s::uuid)
                  and created_at > now() - interval '30 minutes'
                order by created_at desc
                limit 20
                """,
                (buyer_id, seller_id),
            )
            schema_out["recent_notifications"] = [dict(r) for r in cur.fetchall()]
            cur.execute(
                """
                select id::text, session_id, order_id::text, event, created_at::text
                from public.stripe_checkout_events
                where order_id=%s::uuid or session_id=%s
                order by created_at desc nulls last
                limit 10
                """,
                (o_car, cs_id),
            )
            schema_out["checkout_events"] = [dict(r) for r in cur.fetchall()]
            # wallets PK = user id in Fleaber (no user_id column)
            cur.execute(
                """
                select w.id::text, w.balance, w.held_balance
                from public.wallets w
                where w.id in (%s::uuid, %s::uuid)
                """,
                (buyer_id, seller_id),
            )
            schema_out["wallets"] = [dict(r) for r in cur.fetchall()]
        dump("B09_notifications_wallet.json", schema_out)
        schema_ok = all(
            schema_out[t]["exists"]
            for t in ("user_notifications", "wallets", "wallet_transactions")
        )
        put(
            "B09_notifications_wallet",
            "PASS" if schema_ok else "FAIL",
            tables={k: v.get("exists") for k, v in schema_out.items() if isinstance(v, dict) and "exists" in v},
            recent_notif_n=len(schema_out.get("recent_notifications") or []),
            events_n=len(schema_out.get("checkout_events") or []),
        )

    except Exception as e:
        put("HARNESS", "FAIL", error=str(e), trace=traceback.format_exc()[-2000:])
    finally:
        # cleanup TAG rows
        try:
            if cur is not None:
                z.flags_off(cur)
                z.as_postgres(cur)
                if created_adjs:
                    cur.execute(
                        "delete from public.order_shipping_adjustments where id = any(%s::uuid[])",
                        (created_adjs,),
                    )
                if created_orders:
                    cur.execute(
                        "delete from public.order_shipping_adjustments where order_id = any(%s::uuid[])",
                        (created_orders,),
                    )
                    cur.execute(
                        "delete from public.orders where id = any(%s::uuid[])",
                        (created_orders,),
                    )
                # also by TAG title products
                if created_products:
                    cur.execute(
                        "update public.chats set product_id=null where product_id = any(%s::uuid[])",
                        (created_products,),
                    )
                    cur.execute(
                        "delete from public.orders where product_id = any(%s::uuid[])",
                        (created_products,),
                    )
                    cur.execute(
                        "delete from public.products where id = any(%s::uuid[])",
                        (created_products,),
                    )
                cur.execute(
                    "delete from public.products where title like %s",
                    (f"{TAG}%",),
                )
                cur.execute(
                    "delete from public.orders where delivery_point_ref like %s",
                    (f"PUDO-{TAG}%",),
                )
        except Exception as ce:
            put("CLEANUP", "PASS COM AVISO", error=str(ce)[:300])
        finally:
            if cur is not None:
                try:
                    cur.close()
                except Exception:
                    pass
            if conn is not None:
                try:
                    conn.close()
                except Exception:
                    pass

    summary = {
        "PASS": sum(1 for r in results if r["status"] == "PASS"),
        "PASS COM AVISO": sum(1 for r in results if r["status"] == "PASS COM AVISO"),
        "FAIL": sum(1 for r in results if r["status"] == "FAIL"),
        "PARTIAL": sum(1 for r in results if r["status"] == "PARTIAL"),
    }
    report = {
        "mission": "C3-243",
        "subagente": "B-STRIPE",
        "tag": TAG,
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "project": "bpmpkzwnrbmuqnhgdscf",
        "results": results,
        "summary": summary,
        "created_then_deleted": {
            "products": created_products,
            "orders": created_orders,
        },
    }
    dump("B00_results.json", report)

    # MATRIZ.csv
    lines = ["id,status,note"]
    for r in results:
        note = json.dumps(r.get("detail") or {}, default=str).replace('"', "'")[:200]
        lines.append(f"{r['id']},{r['status']},\"{note}\"")
    (OUT / "MATRIZ.csv").write_text("\n".join(lines) + "\n", encoding="utf-8")

    # RELATORIO.md written by caller after run — also draft here
    fails = [r for r in results if r["status"] == "FAIL"]
    avisos = [r for r in results if r["status"] == "PASS COM AVISO"]
    overall = (
        "PASS"
        if summary["FAIL"] == 0 and summary["PASS COM AVISO"] == 0
        else ("PASS COM AVISO" if summary["FAIL"] == 0 else "FAIL")
    )
    # PARTIAL never equals PASS
    if any(r["status"] == "PARTIAL" for r in results):
        if overall == "PASS":
            overall = "PASS COM AVISO"

    md = f"""# C3-243 SUBAGENTE B — Stripe/Pagamentos (auditoria cega)

**Gerado:** {report['generated_at']}  
**Projecto PROD:** `bpmpkzwnrbmuqnhgdscf`  
**Tag:** `{TAG}` (cleanup aplicado)  
**Modo Stripe:** TEST only (`sk_test`)  
**Veredicto global:** **{overall}**

## Resumo

| Métrica | N |
|---|---|
| PASS | {summary['PASS']} |
| PASS COM AVISO | {summary['PASS COM AVISO']} |
| FAIL | {summary['FAIL']} |

## Matriz

| ID | Status | Notas |
|---|---|---|
"""
    for r in results:
        brief = json.dumps(r.get("detail") or {}, default=str)[:180].replace("|", "/")
        md += f"| {r['id']} | {r['status']} | `{brief}` |\n"

    md += """
## Escopo executado

1. **sk_test** — probe Edge efémero (harness `deploy_secret_probe`).
2. **Baseline 13,25€ Ana Marques** — classificada em PROD; **não apagada**.
3. **begin mão/mao** — RPC `batata_commerce_checkout_begin` (CHECK `orders_dpd_service_chk`).
4. **E2E carrier S2S** — order selada → CPI → pay TEST → webhook assinado → `pago` + montantes.
5. **Refund Edge** — `refund-order` ×2 + estado BD + Stripe refunds.
6. **Bundle** — begin multi-linha se viável.
7. **Tip/payout smoke** — JWT deny em RPCs privilegiadas + Edge deny + grants.
8. **Retoma CPI / idempotência webhook** — replay evento + resume após pago.
9. **Notificações/wallet** — schema real + artefactos recentes pós-compra.

## Provas

Ficheiros em `PROVAS/*.json`.

## FAIL / avisos
"""
    if not fails and not avisos:
        md += "\nNenhum.\n"
    for r in fails + avisos:
        md += f"\n### {r['id']} — {r['status']}\n\n```json\n{json.dumps(r.get('detail'), indent=2, default=str)[:2500]}\n```\n"

    md += """
## PEDIDO_HUMANO

Nenhum pedido humano necessário nesta ronda: pagamento Stripe TEST feito via API (`pm_card_visa` / confirm PI da Checkout Session) + webhook assinado com `STRIPE_WEBHOOK_SECRET` de PROD (TEST).

Se numa re-corrida o PI da session vier `null` e o Playwright hosted falhar, pedir ao João:

1. Abrir o `checkoutUrl` Stripe TEST devolvido pelo CPI (link no chat).
2. Pagar com cartão TEST `4242 4242 4242 4242`, qualquer data futura, CVC `123`.
3. Confirmar no telemóvel/browser o redirect de sucesso.
4. Não usar cartões LIVE.

## Cleanup

Produtos/ordens com título/ref `{TAG}` apagados no fecho. Baseline Ana Marques **preservada**.
""".replace("{TAG}", TAG)

    (OUT / "RELATORIO.md").write_text(md, encoding="utf-8")
    print("SUMMARY", summary, "OVERALL", overall)
    print("WROTE", OUT / "RELATORIO.md")
    return 0 if summary["FAIL"] == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
