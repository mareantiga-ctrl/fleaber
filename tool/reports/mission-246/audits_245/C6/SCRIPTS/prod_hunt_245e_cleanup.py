# -*- coding: utf-8 -*-
"""Inspect post-home paid order; full pickup probe; cleanup QA attempts."""
from __future__ import annotations

import importlib.util
import json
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
BUYER_ID = z.os.environ["PROD_TEST_BUYER_H1132_ID"]


def http(method, path, token=None, body=None):
    headers = {"apikey": ANON, "Content-Type": "application/json"}
    headers["Authorization"] = f"Bearer {token or ANON}"
    return z.http(method, f"{BASE}{path}", headers, body)


def main():
    out = {"at": datetime.now(timezone.utc).isoformat(), "phase": "BLIND_E"}
    buyer = z.auth_password(
        z.os.environ["PROD_TEST_BUYER_H1132_EMAIL"],
        z.os.environ["PROD_TEST_BUYER_H1132_PASSWORD"],
    )
    btok = buyer["access_token"]
    conn, Cur = z.pg()
    cur = conn.cursor(cursor_factory=Cur)

    oid = "a10eae79-83f5-4952-a4d8-1de5f5ba1c06"
    cur.execute(
        """
        select id::text, status, shipping_modality, dpd_service, shipping_method,
               shipping_cents_charged, delivery_snapshot_at, delivery_line1,
               coalesce(amount_paid_cents,0) as paid
        from public.orders where id=%s::uuid
        """,
        (oid,),
    )
    state = cur.fetchone()
    out["paid_order_after_home_rpc"] = dict(state) if state else None

    # full pickup probe on same paid order
    c, b = http(
        "POST",
        "/rest/v1/rpc/batata_set_order_delivery_pickup",
        btok,
        {
            "p_order_id": oid,
            "p_pudo_id": "PT12345",
            "p_label": "QA PUDO",
            "p_address1": "Rua QA",
            "p_zip": "1000-001",
            "p_city": "Lisboa",
            "p_country": "PT",
        },
    )
    cur.execute(
        "select shipping_modality, dpd_service, delivery_point_ref from public.orders where id=%s::uuid",
        (oid,),
    )
    after = cur.fetchone()
    out["C245-F-013c2"] = {
        "title": "Paid set_order_delivery_pickup full args",
        "http": c,
        "body": b,
        "after": dict(after) if after else None,
        "classification": "FAIL" if isinstance(b, dict) and b.get("ok") is True else (
            "PASS" if isinstance(b, dict) and b.get("ok") is False else "PARTIAL"
        ),
        "severity": "P1" if isinstance(b, dict) and b.get("ok") is True else None,
    }

    # cleanup qa245 attempts
    cur.execute(
        """
        update public.commerce_checkout_attempts
        set status='payment_abandoned'
        where buyer_id=%s::uuid and client_idempotency_key like 'qa245%%'
          and status in ('payment_processing','pending','open')
        returning id::text
        """,
        (BUYER_ID,),
    )
    abandoned = [r["id"] for r in cur.fetchall()]
    cur.execute(
        """
        update public.orders set status='cancelado'
        where buyer_id=%s::uuid and status in ('reserva_pendente','aguardando_pagamento')
          and checkout_attempt_id in (
            select id from public.commerce_checkout_attempts where client_idempotency_key like 'qa245%%'
          )
        returning id::text
        """,
        (BUYER_ID,),
    )
    cancelled = [r["id"] for r in cur.fetchall()]
    cur.execute(
        """
        update public.commerce_checkout_holds
        set released_at=coalesce(released_at, now())
        where buyer_id=%s::uuid and released_at is null
          and attempt_id in (
            select id from public.commerce_checkout_attempts where client_idempotency_key like 'qa245%%'
          )
        """,
        (BUYER_ID,),
    )
    conn.commit()
    out["cleanup"] = {"abandoned": abandoned, "cancelled": cancelled}

    (OUT / "prod_hunt_245e_cleanup.json").write_text(
        json.dumps(out, indent=2, ensure_ascii=False, default=str), encoding="utf-8"
    )
    print(json.dumps({"home_state_modality": (state or {}).get("shipping_modality"), "pickup": out["C245-F-013c2"]["classification"], "cleanup": out["cleanup"]}, indent=2))
    conn.close()


if __name__ == "__main__":
    main()
