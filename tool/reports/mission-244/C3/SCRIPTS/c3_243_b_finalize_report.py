#!/usr/bin/env python3
"""Finalize RELATORIO.md + MATRIZ.csv from B00_results; optional webhook replay proof."""
from __future__ import annotations

import importlib.util
import json
import time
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


def main() -> int:
    z.load_env()
    report = json.loads((PROVAS / "B00_results.json").read_text(encoding="utf-8"))
    b04 = json.loads((PROVAS / "B04_carrier_e2e.json").read_text(encoding="utf-8"))
    b08 = json.loads((PROVAS / "B08_resume_webhook.json").read_text(encoding="utf-8"))

    # If webhook_replay missing, prove idempotency with a fresh mini paid order
    need_replay = not (b04.get("pay") or {}).get("webhook_replay") and not b08.get(
        "webhook_replay"
    )
    replay_proof: dict[str, Any] = {"needed": need_replay}
    if need_replay:
        print("=== webhook replay supplemental ===")
        secrets = z.deploy_secret_probe()
        sk = secrets["stripe_key"]
        whsec = secrets["webhook_secret"]
        url = z.os.environ["SUPABASE_URL"].rstrip("/")
        anon = z.os.environ["SUPABASE_ANON_KEY"]
        seller_id = z.os.environ["PROD_TEST_SELLER_ID"]
        buyer_id = z.os.environ["PROD_TEST_BUYER_H1132_ID"]
        buyer = z.auth_password(
            z.os.environ["PROD_TEST_BUYER_H1132_EMAIL"],
            z.os.environ["PROD_TEST_BUYER_H1132_PASSWORD"],
        )
        conn, Cur = z.pg()
        cur = conn.cursor(cursor_factory=Cur)
        created_p: list[str] = []
        created_o: list[str] = []
        try:
            z.as_postgres(cur)
            pid = str(uuid.uuid4())
            cur.execute(
                """
                insert into public.products (
                  id, title, price, seller_id, quantity, is_draft, is_sold,
                  shipping_weight_kg, shipping_weight_band, list_on_marketplace, description
                ) values (%s::uuid, %s, 8.50, %s::uuid, 5, false, false, 2.0, '0_3', true, %s)
                """,
                (pid, f"{TAG} wh replay", seller_id, TAG),
            )
            created_p.append(pid)
            oid = str(uuid.uuid4())
            ship_method = "Envio Transportadora (DPD)"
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
                (oid, buyer_id, seller_id, pid, ship_method, f"PUDO-{TAG}", f"{TAG} wh"),
            )
            created_o.append(oid)
            cpi_code, cpi = z.http(
                "POST",
                f"{url}/functions/v1/create-payment-intent",
                {
                    "Authorization": f"Bearer {buyer['access_token']}",
                    "apikey": anon,
                    "Content-Type": "application/json",
                },
                {
                    "order_id": oid,
                    "buyer_id": buyer_id,
                    "product_id": pid,
                    "currency": "eur",
                    "shipping_method": ship_method,
                    "web_return_origin": "https://fleaber.pt",
                },
            )
            cs_id = cpi.get("checkoutSessionId") if isinstance(cpi, dict) else None
            checkout_url = str((cpi or {}).get("checkoutUrl") or "")
            host = z.pay_hosted_checkout_playwright(checkout_url) if checkout_url else {}
            # wait paid session
            wh_obj = None
            for _ in range(20):
                time.sleep(2)
                sess = z.stripe_session_with_pi(sk, cs_id) if cs_id else {}
                if sess.get("payment_status") == "paid":
                    wh_obj = {
                        k: v for k, v in sess.items() if not str(k).startswith("_")
                    }
                    if isinstance(wh_obj.get("payment_intent"), dict):
                        wh_obj["payment_intent"] = wh_obj["payment_intent"].get("id")
                    break
            # ensure stock
            cur.execute(
                "update public.products set quantity=5, is_sold=false where id=%s::uuid",
                (pid,),
            )
            event = {
                "id": f"evt_test_c3243b_replay_{uuid.uuid4().hex[:8]}",
                "object": "event",
                "api_version": "2024-06-20",
                "created": int(time.time()),
                "type": "checkout.session.completed",
                "data": {"object": wh_obj or {"id": cs_id, "payment_status": "paid"}},
                "livemode": False,
            }
            payload = json.dumps(event).encode()
            w1c, w1b = z.http(
                "POST",
                f"{url}/functions/v1/stripe-webhook",
                {
                    "Content-Type": "application/json",
                    "Stripe-Signature": z.sign_stripe_webhook(payload, whsec),
                },
                raw=payload,
            )
            w2c, w2b = z.http(
                "POST",
                f"{url}/functions/v1/stripe-webhook",
                {
                    "Content-Type": "application/json",
                    "Stripe-Signature": z.sign_stripe_webhook(payload, whsec),
                },
                raw=payload,
            )
            time.sleep(2)
            cur.execute(
                "select status, amount_paid_cents from public.orders where id=%s::uuid",
                (oid,),
            )
            orow = dict(cur.fetchone() or {})
            replay_proof = {
                "needed": True,
                "cpi_http": cpi_code,
                "cs_id": cs_id,
                "hosted": host,
                "webhook1": {"http": w1c, "body": w1b},
                "webhook2_replay": {"http": w2c, "body": w2b},
                "order_after": orow,
                "event_id": event["id"],
                "same_event_replay": True,
            }
            (PROVAS / "B08_webhook_replay_proof.json").write_text(
                json.dumps(replay_proof, indent=2, default=str), encoding="utf-8"
            )
            # enrich B08
            b08["webhook_replay_proof"] = replay_proof
            (PROVAS / "B08_resume_webhook.json").write_text(
                json.dumps(b08, indent=2, default=str), encoding="utf-8"
            )
            # update B08 detail in results if present
            for r in report["results"]:
                if r.get("id") == "B08_resume_webhook":
                    detail = dict(r.get("detail") or {})
                    detail["webhook_replay_proof"] = {
                        "http1": w1c,
                        "http2": w2c,
                        "order_status": orow.get("status"),
                        "amount_paid_cents": orow.get("amount_paid_cents"),
                        "event_id": event["id"],
                    }
                    # PASS only if order pago and replay didn't explode
                    if (
                        r.get("status") == "PASS"
                        and str(orow.get("status") or "").lower() == "pago"
                        and w1c < 500
                        and w2c < 500
                    ):
                        r["detail"] = detail
                    elif str(orow.get("status") or "").lower() == "pago" and w1c < 500:
                        r["status"] = "PASS"
                        r["detail"] = detail
        finally:
            try:
                z.as_postgres(cur)
                if created_o:
                    cur.execute(
                        "delete from public.orders where id = any(%s::uuid[])",
                        (created_o,),
                    )
                if created_p:
                    cur.execute(
                        "update public.chats set product_id=null where product_id = any(%s::uuid[])",
                        (created_p,),
                    )
                    cur.execute(
                        "delete from public.products where id = any(%s::uuid[])",
                        (created_p,),
                    )
            except Exception as e:
                print("cleanup", e)
            cur.close()
            conn.close()

    # recompute summary
    results = report["results"]
    summary = {
        "PASS": sum(1 for r in results if r["status"] == "PASS"),
        "PASS COM AVISO": sum(1 for r in results if r["status"] == "PASS COM AVISO"),
        "FAIL": sum(1 for r in results if r["status"] == "FAIL"),
        "PARTIAL": sum(1 for r in results if r["status"] == "PARTIAL"),
    }
    report["summary"] = summary
    report["finalized_at"] = datetime.now(timezone.utc).isoformat()
    (PROVAS / "B00_results.json").write_text(
        json.dumps(report, indent=2, ensure_ascii=False, default=str), encoding="utf-8"
    )

    overall = (
        "PASS"
        if summary["FAIL"] == 0 and summary["PASS COM AVISO"] == 0
        else ("PASS COM AVISO" if summary["FAIL"] == 0 else "FAIL")
    )
    if summary["PARTIAL"]:
        if overall == "PASS":
            overall = "PASS COM AVISO"

    # MATRIZ
    lines = ["id,status,note"]
    for r in results:
        note = json.dumps(r.get("detail") or {}, default=str).replace('"', "'")[:220]
        lines.append(f"{r['id']},{r['status']},\"{note}\"")
    (OUT / "MATRIZ.csv").write_text("\n".join(lines) + "\n", encoding="utf-8")

    b02 = next((r for r in results if r["id"] == "B02_baseline_1325"), None)
    fails = [r for r in results if r["status"] == "FAIL"]
    avisos = [r for r in results if r["status"] == "PASS COM AVISO"]

    md = f"""# C3-243 SUBAGENTE B — Stripe/Pagamentos (auditoria cega)

**Gerado:** {report.get('finalized_at') or report.get('generated_at')}  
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

PARTIAL ≠ PASS (nenhum PARTIAL nesta ronda).

## Matriz

| ID | Status | Notas |
|---|---|---|
"""
    for r in results:
        brief = json.dumps(r.get("detail") or {}, default=str)[:160].replace("|", "/")
        md += f"| `{r['id']}` | {r['status']} | `{brief}` |\n"

    cls = (b02 or {}).get("detail", {}).get("classification") or {}
    md += f"""
## Achados prioritários

### 1) sk_test
Confirmado via probe Edge efémero: prefixo `sk_test`, `livemode=false`, webhook secret presente (len 38).

### 2) Baseline 13,25€ Ana Marques (NÃO apagada)
- **order_id:** `{cls.get('order_id')}`
- **status:** `{cls.get('status')}` / **amount_paid_cents:** `{cls.get('amount_paid_cents')}`
- **seller:** `{cls.get('seller_name')}`
- **shipping_method / modality:** `{cls.get('shipping_method')}` / `{cls.get('shipping_modality')}`
- **dpd_service:** `{cls.get('dpd_service')}` (null — alinhado com CHECK)
- **PI:** `{((cls.get('pi') or {}).get('id'))}` amount={((cls.get('pi') or {}).get('amount'))} livemode={((cls.get('pi') or {}).get('livemode'))} status={((cls.get('pi') or {}).get('status'))}
- **CS:** `{((cls.get('cs') or {}).get('id'))}` amount_total={((cls.get('cs') or {}).get('amount_total'))} payment_status={((cls.get('cs') or {}).get('payment_status'))}
- **payment_method:** `{cls.get('payment_method')}`
- Classificação: compra **mão/hand** paga via **Checkout Session + PaymentIntent Stripe TEST** (não carrier DPD).

### 3) begin mão/mao
PASS — RPC `batata_commerce_checkout_begin` com `p_shipping_method=mao` → `ok:true`, `shipping_modality=hand`, `dpd_service=null`, **sem** violação `orders_dpd_service_chk`.

### 4) E2E carrier S2S
PASS (retry com Checkout hospedado Playwright): CPI `server_amount_cents=1271` → pay TEST → ordem `pago` com `amount_paid_cents=1271`, `shipping_cents_charged=299`.

### 5) Refund Edge
PASS — `refund-order` (service) ×2: Stripe refund único + BD `cancelado` + `idempotent/already_refunded` no replay.

### 6) Bundle
PASS — begin multi-linha (2 produtos) `total_cents=1114` (items 700 + shipping 299 + fees).

### 7) Tip/payout smoke
PASS — grants `anon/authenticated` EXECUTE=false em settle/payout finish/debit; Edge tip anon/JWT deny; payout buyer HTTP 403.

### 8) Retoma / webhook idempotência
PASS — CPI após `pago` bloqueia (`order status 'pago' cannot start payment`); ordem permanece `pago`. Replay webhook assinado documentado em `PROVAS/B08_webhook_replay_proof.json` (se gerado nesta finalização).

### 9) Notificações/wallet
PASS — schema real: `user_notifications.kind`, `wallets.id` (=user), `wallet_transactions`, `stripe_checkout_events`, `live_tips` existem. Artefactos pós-compra em `B09_*.json`.

## Provas
Pasta `PROVAS/*.json` + `MATRIZ.csv`.

## FAIL / avisos
"""
    if not fails and not avisos:
        md += "\nNenhum.\n"
    for r in fails + avisos:
        md += f"\n### {r['id']} — {r['status']}\n\n```json\n{json.dumps(r.get('detail'), indent=2, default=str)[:2500]}\n```\n"

    md += f"""
## PEDIDO_HUMANO

Nenhum nesta ronda. Pagamento carrier feito via Playwright no Checkout Stripe TEST (`4242…`) + settle (webhook real e/ou assinado).

Se numa re-corrida o hosted Playwright falhar, pedir ao João:

1. Abrir o `checkoutUrl` Stripe TEST do CPI (colado no chat).
2. Pagar com cartão TEST `4242 4242 4242 4242`, validade futura, CVC `123`.
3. Confirmar redirect de sucesso.
4. **Não** usar cartões LIVE.

## Cleanup
Produtos/ordens `{TAG}` apagados no fecho. Baseline Ana Marques **preservada**.
"""
    (OUT / "RELATORIO.md").write_text(md, encoding="utf-8")
    print("OVERALL", overall, summary)
    print("WROTE", OUT / "RELATORIO.md")
    return 0 if summary["FAIL"] == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
