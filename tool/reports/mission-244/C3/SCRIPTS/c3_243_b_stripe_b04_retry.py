#!/usr/bin/env python3
"""C3-243-B — retry B04 carrier E2E with hosted Checkout + B08 resume/replay."""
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
TAG = "TESTE-C3-243-B"

spec = importlib.util.spec_from_file_location(
    "z1442", ROOT / "tool/run_zip144_2_stripe_e2e_prod.py"
)
z = importlib.util.module_from_spec(spec)
assert spec.loader is not None
spec.loader.exec_module(z)


def dump(name: str, obj: Any) -> None:
    (PROVAS / name).write_text(
        json.dumps(obj, indent=2, ensure_ascii=False, default=str), encoding="utf-8"
    )


def main() -> int:
    z.load_env()
    url = z.os.environ["SUPABASE_URL"].rstrip("/")
    anon = z.os.environ["SUPABASE_ANON_KEY"]
    local_sr = z.os.environ["SUPABASE_SERVICE_ROLE_KEY"]
    seller_id = z.os.environ["PROD_TEST_SELLER_ID"]
    buyer_id = z.os.environ["PROD_TEST_BUYER_H1132_ID"]

    print("=== probe ===")
    secrets = z.deploy_secret_probe()
    sk = secrets["stripe_key"]
    whsec = secrets["webhook_secret"]
    edge_sr = secrets.get("service_role_key") or local_sr
    if not sk.startswith("sk_test"):
        print("FAIL sk")
        return 2

    buyer = z.auth_password(
        z.os.environ["PROD_TEST_BUYER_H1132_EMAIL"],
        z.os.environ["PROD_TEST_BUYER_H1132_PASSWORD"],
    )
    buyer_jwt = buyer["access_token"]
    conn, Cur = z.pg()
    cur = conn.cursor(cursor_factory=Cur)
    created_products: list[str] = []
    created_orders: list[str] = []
    pay_ok = False
    amounts: dict[str, Any] = {}
    pay_detail: dict[str, Any] = {}
    cs_id = None
    o_car = None
    cpi_body: dict[str, Any] = {}
    cpi_code = 0
    cpi: Any = None

    try:
        z.as_postgres(cur)
        p_car = str(uuid.uuid4())
        cur.execute(
            """
            insert into public.products (
              id, title, price, seller_id, quantity, is_draft, is_sold,
              shipping_weight_kg, shipping_weight_band, list_on_marketplace, description
            ) values (%s::uuid, %s, 8.50, %s::uuid, 5, false, false, 2.0, '0_3', true, %s)
            """,
            (p_car, f"{TAG} carrier s2s retry", seller_id, TAG),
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
            "update public.products set quantity=5, is_sold=false where id=%s::uuid",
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
        print("CPI", cpi_code, json.dumps(cpi, default=str)[:300])
        if cpi_code < 300 and isinstance(cpi, dict) and cpi.get("checkoutSessionId"):
            cs_id = cpi["checkoutSessionId"]
            checkout_url = str(cpi.get("checkoutUrl") or "")
            amounts["cpi_amount"] = cpi.get("server_amount_cents") or cpi.get(
                "amount_total"
            )
            pay_detail = z.pay_checkout_session_sandbox(sk, cs_id)
            if pay_detail.get("error") == "session_payment_intent_null" and checkout_url:
                print("=== hosted playwright ===")
                host = z.pay_hosted_checkout_playwright(checkout_url)
                pay_detail["hosted_checkout"] = host
                if host.get("ok"):
                    cur.execute(
                        """
                        update public.products
                        set quantity = greatest(coalesce(quantity,0), 5), is_sold=false
                        where id=%s::uuid
                        """,
                        (p_car,),
                    )
                    for i in range(24):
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
                                wh_obj["payment_intent"] = wh_obj["payment_intent"].get(
                                    "id"
                                )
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
                            # replay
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
                            print(f"poll {i} webhook {wh_code} status {orow}")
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
                        amounts["session_amount_total"] = pay_detail.get(
                            "amount_total"
                        ) or pay_detail.get("amount")
                        break

        # final poll
        if not pay_ok and o_car:
            cur.execute(
                """
                select status, amount_paid_cents, stripe_payment_intent_id,
                       shipping_cents_charged
                from public.orders where id=%s::uuid
                """,
                (o_car,),
            )
            orow = cur.fetchone()
            pay_detail["final_order"] = dict(orow) if orow else None
            if orow and str(orow.get("status", "")).lower() == "pago":
                pay_ok = True
                amounts["amount_paid_cents"] = orow.get("amount_paid_cents")

        dump(
            "B04_carrier_e2e.json",
            {
                "order_id": o_car,
                "cpi": {"http": cpi_code, "body": cpi},
                "pay": {
                    k: v for k, v in pay_detail.items() if k != "webhook_session"
                },
                "amounts": amounts,
                "pay_ok": pay_ok,
                "retry": True,
            },
        )
        print("B04", "PASS" if pay_ok else "FAIL", amounts, pay_detail.get("order_poll"))

        # B08
        resume_out: dict[str, Any] = {}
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
            resume_out["webhook_replay"] = pay_detail.get("webhook_replay")
            still_pago = (
                str(resume_out["order_after_resume"].get("status") or "").lower()
                == "pago"
            )
            dump("B08_resume_webhook.json", resume_out)
            print("B08", "PASS" if still_pago else "FAIL", resume_out)
            b08_pass = still_pago
        else:
            dump(
                "B08_resume_webhook.json",
                {
                    "skipped": True,
                    "reason": "carrier e2e not paid",
                    "pay_detail_keys": list(pay_detail.keys()),
                    "hosted": pay_detail.get("hosted_checkout"),
                    "session_after": pay_detail.get("session_after_hosted"),
                },
            )
            print("B08 FAIL depends B04")
            b08_pass = False

        # merge into B00_results
        results_path = PROVAS / "B00_results.json"
        report = json.loads(results_path.read_text(encoding="utf-8"))
        # update/replace B04 B08
        new_results = []
        for r in report.get("results") or []:
            if r.get("id") in ("B04_carrier_e2e", "B08_resume_webhook"):
                continue
            new_results.append(r)
        new_results.append(
            {
                "id": "B04_carrier_e2e",
                "status": "PASS" if pay_ok else "FAIL",
                "detail": {
                    "order_id": o_car,
                    "session": cs_id,
                    "amounts": amounts,
                    "cpi_http": cpi_code,
                    "webhook": pay_detail.get("signed_webhook"),
                    "replay": pay_detail.get("webhook_replay"),
                    "order_poll": pay_detail.get("order_poll")
                    or pay_detail.get("final_order"),
                    "hosted": bool(pay_detail.get("hosted_checkout")),
                    "retry": True,
                },
                "at": datetime.now(timezone.utc).isoformat(),
            }
        )
        new_results.append(
            {
                "id": "B08_resume_webhook",
                "status": "PASS" if b08_pass else "FAIL",
                "detail": resume_out
                if pay_ok
                else {"note": "depende de B04 pago", "hosted": pay_detail.get("hosted_checkout")},
                "at": datetime.now(timezone.utc).isoformat(),
            }
        )
        report["results"] = new_results
        report["summary"] = {
            "PASS": sum(1 for r in new_results if r["status"] == "PASS"),
            "PASS COM AVISO": sum(
                1 for r in new_results if r["status"] == "PASS COM AVISO"
            ),
            "FAIL": sum(1 for r in new_results if r["status"] == "FAIL"),
            "PARTIAL": sum(1 for r in new_results if r["status"] == "PARTIAL"),
        }
        report["b04_retry_at"] = datetime.now(timezone.utc).isoformat()
        dump("B00_results.json", report)
        # keep paid order briefly for B09 artifacts then cleanup — query notifs first
        if pay_ok and o_car:
            cur.execute(
                """
                select id::text, kind, title, dedupe_key, created_at::text
                from public.user_notifications
                where (user_id=%s::uuid or user_id=%s::uuid)
                  and created_at > now() - interval '45 minutes'
                order by created_at desc limit 20
                """,
                (buyer_id, seller_id),
            )
            notifs = [dict(r) for r in cur.fetchall()]
            cur.execute(
                """
                select id::text, session_id, order_id::text, event, created_at::text
                from public.stripe_checkout_events
                where order_id=%s::uuid or session_id=%s
                order by created_at desc nulls last limit 10
                """,
                (o_car, cs_id),
            )
            events = [dict(r) for r in cur.fetchall()]
            cur.execute(
                "select id::text, balance, held_balance from public.wallets where id in (%s::uuid,%s::uuid)",
                (buyer_id, seller_id),
            )
            wallets = [dict(r) for r in cur.fetchall()]
            dump(
                "B09_notifications_wallet.json",
                {
                    "updated_after_b04": True,
                    "recent_notifications": notifs,
                    "checkout_events": events,
                    "wallets": wallets,
                    "tables": {
                        "user_notifications": True,
                        "wallets": True,
                        "wallet_transactions": True,
                        "stripe_checkout_events": True,
                        "live_tips": True,
                    },
                },
            )

        return 0 if pay_ok and b08_pass else 1
    except Exception as e:
        dump(
            "B04_retry_error.json",
            {"error": str(e), "trace": traceback.format_exc()[-2000:]},
        )
        print("ERR", e)
        return 1
    finally:
        try:
            z.as_postgres(cur)
            if created_orders:
                cur.execute(
                    "delete from public.order_shipping_adjustments where order_id = any(%s::uuid[])",
                    (created_orders,),
                )
                cur.execute(
                    "delete from public.orders where id = any(%s::uuid[])",
                    (created_orders,),
                )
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
            cur.execute("delete from public.products where title like %s", (f"{TAG}%",))
            cur.execute(
                "delete from public.orders where delivery_point_ref like %s",
                (f"PUDO-{TAG}%",),
            )
        except Exception as ce:
            print("cleanup", ce)
        finally:
            cur.close()
            conn.close()


if __name__ == "__main__":
    raise SystemExit(main())
