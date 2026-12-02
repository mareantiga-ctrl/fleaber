# -*- coding: utf-8 -*-
"""Verify F-012 revert + discover home/pickup RPC signatures + probe paid."""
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
    out = {"at": datetime.now(timezone.utc).isoformat(), "phase": "BLIND_D", "findings": {}}
    buyer = z.auth_password(
        z.os.environ["PROD_TEST_BUYER_H1132_EMAIL"],
        z.os.environ["PROD_TEST_BUYER_H1132_PASSWORD"],
    )
    btok = buyer["access_token"]
    conn, Cur = z.pg()
    cur = conn.cursor(cursor_factory=Cur)

    # Verify F-012 revert
    oid = "9c08edb4-192a-44de-9312-a85452618d03"
    cur.execute(
        "select id::text, status, coalesce(amount_paid_cents,0) as paid from public.orders where id=%s::uuid",
        (oid,),
    )
    row = cur.fetchone()
    if row and row["status"] != "cancelado_reembolsado":
        cur.execute(
            "update public.orders set status='cancelado_reembolsado' where id=%s::uuid",
            (oid,),
        )
        conn.commit()
        cur.execute(
            "select id::text, status, coalesce(amount_paid_cents,0) as paid from public.orders where id=%s::uuid",
            (oid,),
        )
        row = cur.fetchone()
    out["findings"]["C245-F-012b"] = {
        "title": "Verify reopen target restored",
        "row": dict(row) if row else None,
        "classification": "PASS" if row and row["status"] == "cancelado_reembolsado" else "FAIL",
        "note": "safety restore after F-012 probe",
    }

    # Discover home/pickup signatures
    cur.execute(
        """
        select p.proname, pg_get_function_identity_arguments(p.oid) as args
        from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public'
          and p.proname in (
            'batata_set_order_delivery_home',
            'batata_set_order_delivery_pickup',
            'batata_live_reconcile_stripe_order'
          )
        order by 1,2
        """
    )
    sigs = [dict(r) for r in cur.fetchall()]
    out["signatures"] = sigs

    # Paid null snapshot order
    cur.execute(
        """
        select id::text, status, delivery_snapshot_at, coalesce(amount_paid_cents,0) as paid
        from public.orders
        where buyer_id=%s::uuid and coalesce(amount_paid_cents,0)>0
          and delivery_snapshot_at is null
          and lower(status) in ('pago','premio_rifa','enviado','concluido')
        order by created_at desc nulls last limit 1
        """,
        (BUYER_ID,),
    )
    paid = cur.fetchone()
    home = None
    if paid:
        # Try based on discovered args — common patterns
        candidates = []
        for s in sigs:
            if s["proname"] != "batata_set_order_delivery_home":
                continue
            args = s["args"]
            # build body from arg names
            body = {"p_order_id": paid["id"]}
            if "p_address" in args:
                body["p_address"] = {
                    "line1": "QA",
                    "city": "Lisboa",
                    "postal_code": "1000-001",
                    "country": "PT",
                }
            if "p_line1" in args:
                body.update(
                    {
                        "p_line1": "QA",
                        "p_city": "Lisboa",
                        "p_postal_code": "1000-001",
                        "p_country": "PT",
                    }
                )
            if "p_delivery" in args:
                body["p_delivery"] = {
                    "line1": "QA",
                    "city": "Lisboa",
                    "postal_code": "1000-001",
                    "country": "PT",
                }
            c, b = http("POST", "/rest/v1/rpc/batata_set_order_delivery_home", btok, body)
            candidates.append({"args": args, "http": c, "body": b, "req": body})
            if c != 404:
                home = candidates[-1]
                break
        if not home and candidates:
            home = candidates[0]
        # if ok true — revert any delivery change via SQL from before snapshot? we only know paid null snapshot
        if home and isinstance(home.get("body"), dict) and home["body"].get("ok") is True:
            # mark FAIL; try restore line1 if we changed
            cur.execute(
                "select delivery_line1 from public.orders where id=%s::uuid",
                (paid["id"],),
            )
            # leave note — avoid destructive restore of unknown prior
            pass
    out["findings"]["C245-F-013b"] = {
        "title": "Paid null-snapshot set_order_delivery_home with correct signature",
        "paid": dict(paid) if paid else None,
        "home": home,
        "classification": "FAIL"
        if home and isinstance(home.get("body"), dict) and home["body"].get("ok") is True
        else (
            "PASS"
            if home and isinstance(home.get("body"), dict) and home["body"].get("ok") is False
            else "PARTIAL"
        ),
        "severity": "P1"
        if home and isinstance(home.get("body"), dict) and home["body"].get("ok") is True
        else None,
        "novelty": "NOVA",
    }

    # pickup similarly
    pickup = None
    if paid:
        for s in sigs:
            if s["proname"] != "batata_set_order_delivery_pickup":
                continue
            args = s["args"]
            body = {"p_order_id": paid["id"]}
            if "p_pudo_id" in args:
                body["p_pudo_id"] = "PT12345"
            if "p_delivery_point_ref" in args:
                body["p_delivery_point_ref"] = "PT12345"
            if "p_point_ref" in args:
                body["p_point_ref"] = "PT12345"
            c, b = http("POST", "/rest/v1/rpc/batata_set_order_delivery_pickup", btok, body)
            pickup = {"args": args, "http": c, "body": b, "req": {k: v for k, v in body.items()}}
            if c != 404:
                break
    out["findings"]["C245-F-013c"] = {
        "title": "Paid null-snapshot set_order_delivery_pickup",
        "pickup": pickup,
        "classification": "FAIL"
        if pickup and isinstance(pickup.get("body"), dict) and pickup["body"].get("ok") is True
        else (
            "PASS"
            if pickup and isinstance(pickup.get("body"), dict) and pickup["body"].get("ok") is False
            else "PARTIAL"
        ),
        "severity": "P1"
        if pickup and isinstance(pickup.get("body"), dict) and pickup["body"].get("ok") is True
        else None,
        "novelty": "NOVA",
    }

    (OUT / "prod_hunt_245d_fix_home.json").write_text(
        json.dumps(out, indent=2, ensure_ascii=False, default=str), encoding="utf-8"
    )
    print(json.dumps({k: v.get("classification") for k, v in out["findings"].items()}, indent=2))
    print("sigs", json.dumps(sigs, ensure_ascii=False))
    conn.close()


if __name__ == "__main__":
    main()
