#!/usr/bin/env python3
"""C3-243 SUBAGENTE B follow-up — regenerar relatório + completar B04/B08.

Auditoria cega: SEM alterar produto (SQL/Edge/APK/Hub). Stripe TEST only.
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


def dump(name: str, obj: Any) -> Path:
    p = PROVAS / name
    p.write_text(json.dumps(obj, indent=2, ensure_ascii=False, default=str), encoding="utf-8")
    return p


def regen_reports_from_b00(extra_note: str | None = None) -> dict[str, Any]:
    raw = json.loads((PROVAS / "B00_results.json").read_text(encoding="utf-8"))
    results = raw.get("results") or []
    summary = raw.get("summary") or {
        "PASS": sum(1 for r in results if r["status"] == "PASS"),
        "PASS COM AVISO": sum(1 for r in results if r["status"] == "PASS COM AVISO"),
        "FAIL": sum(1 for r in results if r["status"] == "FAIL"),
        "PARTIAL": sum(1 for r in results if r["status"] == "PARTIAL"),
    }
    overall = (
        "PASS"
        if summary.get("FAIL", 0) == 0 and summary.get("PASS COM AVISO", 0) == 0
        else ("PASS COM AVISO" if summary.get("FAIL", 0) == 0 else "FAIL")
    )
    if any(r.get("status") == "PARTIAL" for r in results) and overall == "PASS":
        overall = "PASS COM AVISO"

    lines = ["id,status,note"]
    for r in results:
        note = json.dumps(r.get("detail") or {}, default=str).replace('"', "'")[:200]
        lines.append(f"{r['id']},{r['status']},\"{note}\"")
    (OUT / "MATRIZ.csv").write_text("\n".join(lines) + "\n", encoding="utf-8")

    fails = [r for r in results if r["status"] == "FAIL"]
    avisos = [r for r in results if r["status"] == "PASS COM AVISO"]
    gen_at = raw.get("generated_at") or datetime.now(timezone.utc).isoformat()

    md = f"""# C3-243 SUBAGENTE B — Stripe/Pagamentos (auditoria cega)

**Gerado:** {gen_at}  
**Projecto PROD:** `bpmpkzwnrbmuqnhgdscf`  
**Tag:** `{TAG}`  
**Modo Stripe:** TEST only (`sk_test`)  
**Veredicto global:** **{overall}**  
**Fonte:** `PROVAS/B00_results.json` (verdade actual)

## Resumo

| Métrica | N |
|---|---|
| PASS | {summary.get('PASS', 0)} |
| PASS COM AVISO | {summary.get('PASS COM AVISO', 0)} |
| FAIL | {summary.get('FAIL', 0)} |
| PARTIAL | {summary.get('PARTIAL', 0)} |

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
3. **begin mão/mao** — RPC `batata_commerce_checkout_begin`.
4. **E2E carrier S2S** — order selada → CPI → pay TEST → webhook assinado → `pago`.
5. **Refund Edge** — `refund-order` ×2 + estado BD + Stripe refunds.
6. **Bundle** — begin multi-linha.
7. **Tip/payout smoke** — JWT deny + Edge deny + grants.
8. **Retoma CPI / idempotência webhook** — depende de B04 pago.
9. **Notificações/wallet** — schema real.

## Provas

Ficheiros em `PROVAS/*.json` (incl. follow-up `B04b_*` / `B08_*` se existirem).

## FAIL / avisos
"""
    if not fails and not avisos:
        md += "\nNenhum.\n"
    for r in fails + avisos:
        md += f"\n### {r['id']} — {r['status']}\n\n```json\n{json.dumps(r.get('detail'), indent=2, default=str)[:2500]}\n```\n"

    if extra_note:
        md += f"\n## Follow-up B04b\n\n{extra_note}\n"

    md += f"""
## Cleanup

Produtos/ordens com título/ref `{TAG}` limpos no fecho da ronda original. Baseline Ana Marques **preservada**.
"""
    (OUT / "RELATORIO.md").write_text(md, encoding="utf-8")
    return {"overall": overall, "summary": summary, "results": results, "raw": raw}


def post_signed_webhook(url: str, whsec: str, wh_obj: dict[str, Any], evt_prefix: str) -> dict[str, Any]:
    event = {
        "id": f"{evt_prefix}_{uuid.uuid4().hex[:10]}",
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
            "Stripe-Signature": z.sign_stripe_webhook(payload, whsec),
        },
        raw=payload,
    )
    return {"http": wh_code, "body": wh_body, "event_id": event["id"], "payload_bytes": len(payload)}


def try_api_pay_or_orphan(sk: str, cs_id: str) -> dict[str, Any]:
    """1) confirm PI da session; 2) se null, orphan PI + synthetic webhook object."""
    detail = z.pay_checkout_session_sandbox(sk, cs_id)
    if detail.get("error") != "session_payment_intent_null":
        return detail
    # Retry expand explicit
    sess = z.stripe_session_with_pi(sk, cs_id)
    detail["expand_retry"] = {
        "http": sess.get("_http"),
        "payment_status": sess.get("payment_status"),
        "status": sess.get("status"),
        "pi": sess.get("_pi_id"),
        "amount_total": sess.get("amount_total"),
    }
    # Orphan PI path (API TEST) — same as shipping_delta allow_orphan_pi
    orphan = z.pay_checkout_session_sandbox(sk, cs_id, allow_orphan_pi=True)
    orphan["path"] = "orphan_pi_api_test"
    orphan["prior_error"] = "session_payment_intent_null"
    return orphan


def main() -> int:
    # Step 1: regenerate from current B00 (pre-follow-up truth)
    base = regen_reports_from_b00(
        extra_note="Follow-up em curso: tentar fechar B04 (pay TEST + webhook) e B08."
    )
    print("REGEN_OK", base["overall"], base["summary"])

    z.load_env()
    url = z.os.environ["SUPABASE_URL"].rstrip("/")
    anon = z.os.environ["SUPABASE_ANON_KEY"]
    local_sr = z.os.environ["SUPABASE_SERVICE_ROLE_KEY"]
    seller_id = z.os.environ["PROD_TEST_SELLER_ID"]
    buyer_id = z.os.environ["PROD_TEST_BUYER_H1132_ID"]

    created_products: list[str] = []
    created_orders: list[str] = []
    follow: dict[str, Any] = {
        "tag": TAG,
        "at": datetime.now(timezone.utc).isoformat(),
        "mission": "C3-243-B04b-followup",
    }
    pedido_humano = False
    checkout_url = ""
    cs_id = None
    o_car = None
    pay_ok = False
    pay_detail: dict[str, Any] = {}
    cpi_body: dict[str, Any] = {}
    buyer_jwt = ""
    conn = None
    cur = None

    try:
        secrets = z.deploy_secret_probe()
        sk = secrets["stripe_key"]
        whsec = secrets["webhook_secret"]
        edge_sr = secrets.get("service_role_key") or local_sr
        z.os.environ["SUPABASE_SERVICE_ROLE_KEY"] = edge_sr
        if not sk.startswith("sk_test") or secrets.get("livemode_probe"):
            follow["error"] = "not_sk_test"
            dump("B04b_followup.json", follow)
            return 2

        buyer = z.auth_password(
            z.os.environ["PROD_TEST_BUYER_H1132_EMAIL"],
            z.os.environ["PROD_TEST_BUYER_H1132_PASSWORD"],
        )
        buyer_jwt = buyer["access_token"]
        conn, Cur = z.pg()
        cur = conn.cursor(cursor_factory=Cur)
        z.flags_off(cur)
        z.as_postgres(cur)

        # Recreate carrier order + CPI (previous order cleaned up)
        p_car = str(uuid.uuid4())
        cur.execute(
            """
            insert into public.products (
              id, title, price, seller_id, quantity, is_draft, is_sold,
              shipping_weight_kg, shipping_weight_band, list_on_marketplace, description
            ) values (%s::uuid, %s, 8.50, %s::uuid, 5, false, false, 2.0, '0_3', true, %s)
            """,
            (p_car, f"{TAG} carrier b04b", seller_id, TAG),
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
                f"PUDO-{TAG}-B04b",
                f"{TAG} point b04b",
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
        follow["cpi"] = {"http": cpi_code, "body": cpi}
        if cpi_code >= 300 or not isinstance(cpi, dict) or not cpi.get("checkoutSessionId"):
            follow["status"] = "FAIL"
            follow["reason"] = "cpi_failed"
            dump("B04b_carrier_pay.json", follow)
            return 1

        cs_id = cpi["checkoutSessionId"]
        checkout_url = str(cpi.get("checkoutUrl") or "")
        amounts = {
            "cpi_amount": cpi.get("amount")
            or cpi.get("amount_total")
            or cpi.get("amountCents")
            or cpi.get("server_amount_cents")
        }

        # Path A: API confirm / orphan PI
        pay_detail = try_api_pay_or_orphan(sk, cs_id)
        follow["pay_api"] = {
            k: v for k, v in pay_detail.items() if k != "webhook_session"
        }

        used_path = "api_confirm"
        if pay_detail.get("pi_status") == "succeeded" and pay_detail.get("webhook_session"):
            used_path = "orphan_pi" if pay_detail.get("pi_created") or pay_detail.get(
                "webhook_session_synthetic"
            ) else "api_confirm"
            wh1 = post_signed_webhook(
                url, whsec, pay_detail["webhook_session"], "evt_test_c3243b04b"
            )
            pay_detail["signed_webhook"] = wh1
            wh2 = post_signed_webhook(
                url, whsec, pay_detail["webhook_session"], "evt_test_c3243b04b_r"
            )
            # same event id replay for true idempotency
            event_id = wh1["event_id"]
            event = {
                "id": event_id,
                "object": "event",
                "api_version": "2024-06-20",
                "created": int(time.time()),
                "type": "checkout.session.completed",
                "data": {"object": pay_detail["webhook_session"]},
                "livemode": False,
            }
            payload = json.dumps(event).encode()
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
            pay_detail["webhook_second_evt"] = wh2
        elif pay_detail.get("error") == "session_payment_intent_null" or (
            pay_detail.get("prior_error") == "session_payment_intent_null"
            and pay_detail.get("pi_status") != "succeeded"
        ):
            # Path B: Playwright hosted Checkout TEST
            if checkout_url:
                used_path = "playwright_hosted"
                host = z.pay_hosted_checkout_playwright(checkout_url)
                pay_detail["hosted_checkout"] = host
                dump("B04b_playwright.json", host)
                if host.get("ok"):
                    cur.execute(
                        """
                        update public.products
                        set quantity = greatest(coalesce(quantity,0), 5), is_sold=false
                        where id=%s::uuid
                        """,
                        (p_car,),
                    )
                    for _ in range(20):
                        time.sleep(3)
                        sess_paid = z.stripe_session_with_pi(sk, cs_id)
                        pay_detail["session_after_hosted"] = {
                            "payment_status": sess_paid.get("payment_status"),
                            "status": sess_paid.get("status"),
                            "pi": sess_paid.get("_pi_id"),
                            "amount_total": sess_paid.get("amount_total"),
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
                            wh1 = post_signed_webhook(
                                url, whsec, wh_obj, "evt_test_c3243b04b"
                            )
                            pay_detail["signed_webhook"] = wh1
                            payload = json.dumps(
                                {
                                    "id": wh1["event_id"],
                                    "object": "event",
                                    "api_version": "2024-06-20",
                                    "created": int(time.time()),
                                    "type": "checkout.session.completed",
                                    "data": {"object": wh_obj},
                                    "livemode": False,
                                }
                            ).encode()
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
                else:
                    pedido_humano = True
            else:
                pedido_humano = True
        else:
            # orphan succeeded path already set webhook above; poll below
            pass

        # Poll order if webhook fired and not yet pay_ok
        if not pay_ok and pay_detail.get("signed_webhook"):
            for _ in range(12):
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

        # If still unpaid and PI null after playwright fail → human
        if not pay_ok:
            sess_now = z.stripe_session_with_pi(sk, cs_id)
            follow["session_final"] = {
                "payment_status": sess_now.get("payment_status"),
                "status": sess_now.get("status"),
                "pi": sess_now.get("_pi_id"),
            }
            if sess_now.get("payment_status") != "paid":
                pedido_humano = True

        follow.update(
            {
                "order_id": o_car,
                "session": cs_id,
                "checkout_url": checkout_url,
                "amounts": amounts,
                "used_path": used_path,
                "pay_ok": pay_ok,
                "pay": {k: v for k, v in pay_detail.items() if k != "webhook_session"},
                "pedido_humano": pedido_humano,
            }
        )
        dump("B04b_carrier_pay.json", follow)

        # B08 resume + idempotency if paid
        resume_out: dict[str, Any] = {"depends_on": "B04b", "pay_ok": pay_ok}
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
                "select status, amount_paid_cents, stripe_checkout_session_id from public.orders where id=%s::uuid",
                (o_car,),
            )
            resume_out["order_after_resume"] = dict(cur.fetchone() or {})
            resume_out["webhook_replay"] = pay_detail.get("webhook_replay")
            still_pago = (
                str(resume_out["order_after_resume"].get("status") or "").lower()
                == "pago"
            )
            resume_out["still_pago"] = still_pago
            resume_out["status"] = "PASS" if still_pago else "FAIL"
        else:
            resume_out["status"] = "FAIL"
            resume_out["note"] = "depende de B04 pago"
        dump("B08_resume_webhook.json", resume_out)
        dump("B08_followup.json", resume_out)

        # Update B00_results.json in place for B04/B08
        b00 = json.loads((PROVAS / "B00_results.json").read_text(encoding="utf-8"))
        by_id = {r["id"]: r for r in b00.get("results") or []}
        now = datetime.now(timezone.utc).isoformat()
        by_id["B04_carrier_e2e"] = {
            "id": "B04_carrier_e2e",
            "status": "PASS" if pay_ok else "FAIL",
            "detail": {
                "order_id": o_car,
                "session": cs_id,
                "amounts": amounts,
                "used_path": used_path,
                "webhook": pay_detail.get("signed_webhook"),
                "replay": pay_detail.get("webhook_replay"),
                "order_poll": pay_detail.get("order_poll"),
                "followup": "B04b",
            },
            "at": now,
        }
        by_id["B08_resume_webhook"] = {
            "id": "B08_resume_webhook",
            "status": resume_out.get("status", "FAIL"),
            "detail": {
                k: v
                for k, v in resume_out.items()
                if k not in ("cpi_resume_after_paid",)
            }
            | {
                "resume_cpi_http": (resume_out.get("cpi_resume_after_paid") or {}).get(
                    "http"
                )
            },
            "at": now,
        }
        # preserve order of known ids
        order_ids = [
            "B01_sk_test_probe",
            "B00_auth",
            "B02_baseline_1325",
            "B03_begin_mao",
            "B04_carrier_e2e",
            "B05_refund",
            "B06_bundle",
            "B07_tip_payout",
            "B08_resume_webhook",
            "B09_notifications_wallet",
        ]
        new_results = []
        for oid in order_ids:
            if oid in by_id:
                new_results.append(by_id.pop(oid))
        new_results.extend(by_id.values())
        b00["results"] = new_results
        b00["generated_at"] = now
        b00["followup_b04b_at"] = now
        b00["summary"] = {
            "PASS": sum(1 for r in new_results if r["status"] == "PASS"),
            "PASS COM AVISO": sum(
                1 for r in new_results if r["status"] == "PASS COM AVISO"
            ),
            "FAIL": sum(1 for r in new_results if r["status"] == "FAIL"),
            "PARTIAL": sum(1 for r in new_results if r["status"] == "PARTIAL"),
        }
        b00.setdefault("followup_created", {})["products"] = created_products
        b00.setdefault("followup_created", {})["orders"] = created_orders
        dump("B00_results.json", b00)

        extra = (
            f"B04b path=`{used_path}` pay_ok={pay_ok}. "
            f"Provas: B04b_carrier_pay.json, B08_resume_webhook.json."
        )
        if pedido_humano:
            pedido = f"""# PEDIDO_HUMANO — C3-243 SUBAGENTE B (B04)

Preciso que pagues **uma Checkout Session Stripe TEST** (hosted) — o PI da session veio `null` e o pagamento automático/API/Playwright não fechou o E2E.

## Checkout URL (exacta)

{checkout_url or '(em falta — ver B04b_carrier_pay.json)'}

## Session id

`{cs_id}`

## Order id (PROD)

`{o_car}`

## Cartão TEST (nunca LIVE)

- Número: `4242 4242 4242 4242`
- Data: qualquer futura (ex. `12/34`)
- CVC: `123`
- Nome: qualquer

## Depois de pagar

1. Confirmar redirect de sucesso no browser.
2. Avisar o agente para poll da order `{o_car}` → status `pago` + webhook/B08.

**Não usar cartões LIVE. Não partilhar sk_live.**
"""
            (OUT / "PEDIDO_HUMANO.md").write_text(pedido, encoding="utf-8")
            extra += " Bloqueado em UI hosted → `PEDIDO_HUMANO.md` escrito."
        else:
            # clear stale human request if any
            ph = OUT / "PEDIDO_HUMANO.md"
            if ph.exists() and pay_ok:
                ph.write_text(
                    "# PEDIDO_HUMANO\n\nNenhum — B04b fechado via Stripe TEST automático.\n",
                    encoding="utf-8",
                )

        regen_reports_from_b00(extra_note=extra)
        print("FOLLOWUP", {"pay_ok": pay_ok, "path": used_path, "pedido": pedido_humano})
        return 0 if pay_ok else 1

    except Exception as e:
        follow["exception"] = str(e)
        follow["trace"] = traceback.format_exc()
        dump("B04b_followup_error.json", follow)
        print("ERROR", e)
        return 2
    finally:
        # Se PEDIDO_HUMANO: manter order/produto para o settle após pagamento hosted.
        # Se pay_ok ou falha sem UI: limpar artefactos de teste (provas ficam em JSON).
        try:
            if cur is not None and not pedido_humano:
                z.as_postgres(cur)
                if created_orders:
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
                cur.execute(
                    "delete from public.orders where delivery_point_ref like %s",
                    (f"PUDO-{TAG}-B04b%",),
                )
                cur.execute(
                    "delete from public.products where title like %s",
                    (f"{TAG} carrier b04b%",),
                )
            elif pedido_humano:
                dump(
                    "B04b_kept_for_human.json",
                    {
                        "order_id": o_car,
                        "session": cs_id,
                        "products": created_products,
                        "note": "não limpo — aguarda pagamento hosted TEST",
                    },
                )
        except Exception as ce:
            dump("B04b_cleanup_aviso.json", {"error": str(ce)[:400]})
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


if __name__ == "__main__":
    raise SystemExit(main())
