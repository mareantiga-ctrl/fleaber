# -*- coding: utf-8 -*-
"""Recheck F-023 phone list leak; cleanup orphan attempts; auth-recover redirect."""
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
SELLER_ID = z.os.environ["PROD_TEST_SELLER_ID"]


def http(method, path, token=None, body=None):
    headers = {"apikey": ANON, "Content-Type": "application/json"}
    headers["Authorization"] = f"Bearer {token or ANON}"
    return z.http(method, f"{BASE}{path}", headers, body)


def main():
    out = {"at": datetime.now(timezone.utc).isoformat(), "phase": "BLIND_E", "findings": {}}
    buyer = z.auth_password(
        z.os.environ["PROD_TEST_BUYER_H1132_EMAIL"],
        z.os.environ["PROD_TEST_BUYER_H1132_PASSWORD"],
    )
    btok = buyer["access_token"]
    conn, Cur = z.pg()
    cur = conn.cursor(cursor_factory=Cur)

    c, b = http("GET", "/rest/v1/profiles?select=id,phone&limit=20", btok)
    rows = b if isinstance(b, list) else []
    foreign = [r for r in rows if r.get("id") and r["id"] != BUYER_ID]
    foreign_phone = [r for r in foreign if r.get("phone")]
    c2, b2 = http(
        "GET",
        f"/rest/v1/profiles?id=eq.{SELLER_ID}&select=id,phone,display_name,username",
        btok,
    )
    out["findings"]["C243-F-023b"] = {
        "title": "Profiles list: foreign rows with phone?",
        "list_n": len(rows),
        "own_n": sum(1 for r in rows if r.get("id") == BUYER_ID),
        "foreign_n": len(foreign),
        "foreign_with_phone": len(foreign_phone),
        "seller_select_http": c2,
        "seller_select": b2 if not isinstance(b2, list) else b2[:1],
        "classification": "FAIL" if foreign_phone else "PASS",
        "severity": "P0" if foreign_phone else None,
        "note": "Own phone in list is NOT a leak; only foreign phones count",
    }

    # auth-recover open redirect
    evil = "https://evil.example/phish"
    c, b = http(
        "POST",
        "/functions/v1/auth-recover",
        None,
        {
            "email": "qa-nonexistent-243@fleaber.invalid",
            "redirect_to": evil,
        },
    )
    # Also try recover with known buyer email once is already done in F-006; here check if edge accepts evil redirect in response/logs
    out["findings"]["C243-F-029"] = {
        "title": "auth-recover redirect_to evil host",
        "http": c,
        "body": b,
        "accepted_ok": isinstance(b, dict) and b.get("ok") is True,
        "classification": "PARTIAL",
        "severity": "P2",
        "note": "Edge returns generic ok; cannot see GoTrue redirect without mail. Code allowlist must be inspected.",
    }

    # cleanup orphan qa attempts
    cur.execute(
        """
        update public.commerce_checkout_attempts
        set status='payment_abandoned'
        where buyer_id=%s::uuid
          and status in ('payment_processing','pending','open')
          and client_idempotency_key like 'qa243%%'
        returning id::text, status, client_idempotency_key
        """,
        (BUYER_ID,),
    )
    abandoned = [dict(r) for r in cur.fetchall()]
    cur.execute(
        """
        update public.orders
        set status='cancelado'
        where buyer_id=%s::uuid
          and status in ('reserva_pendente','aguardando_pagamento')
          and checkout_attempt_id in (
            select id from public.commerce_checkout_attempts
            where client_idempotency_key like 'qa243%%'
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
            select id from public.commerce_checkout_attempts
            where client_idempotency_key like 'qa243%%'
          )
        """,
        (BUYER_ID,),
    )
    conn.commit()
    out["cleanup"] = {"abandoned": abandoned, "cancelled": cancelled}

    # Ensure free-ship order from F-020 cancelled
    cur.execute(
        "update public.orders set status='cancelado' where id='9554629d-be43-4c78-b291-08aedf73b998'::uuid and status<>'cancelado' returning id::text, status"
    )
    conn.commit()
    out["cleanup"]["f020"] = [dict(r) for r in cur.fetchall()]

    (OUT / "prod_hunt_243e_recheck.json").write_text(
        json.dumps(out, indent=2, ensure_ascii=False, default=str), encoding="utf-8"
    )
    print(json.dumps({k: v.get("classification") for k, v in out["findings"].items()}, indent=2))
    print("cleanup", out["cleanup"])
    conn.close()


if __name__ == "__main__":
    main()
