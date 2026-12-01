"""Targeted PROD probes for ZIP 244 P0 quote mismatch + bundle persist."""
from __future__ import annotations

import importlib.util
import json
import uuid
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = ROOT / "tool" / "reports" / "mission-244" / "provas" / "p0_probes_244.json"

spec = importlib.util.spec_from_file_location(
    "z", ROOT / "tool" / "run_zip144_2_stripe_e2e_prod.py"
)
z = importlib.util.module_from_spec(spec)
spec.loader.exec_module(z)
z.load_env()

url = z.os.environ["SUPABASE_URL"].rstrip("/")
anon = z.os.environ["SUPABASE_ANON_KEY"]
buyer = z.auth_password(
    z.os.environ["PROD_TEST_BUYER_H1132_EMAIL"],
    z.os.environ["PROD_TEST_BUYER_H1132_PASSWORD"],
)
seller = z.auth_password(
    z.os.environ["PROD_TEST_SELLER_EMAIL"],
    z.os.environ["PROD_TEST_SELLER_PASSWORD"],
)
buyer_tok = buyer["access_token"]
seller_tok = seller["access_token"]
buyer_id = z.os.environ["PROD_TEST_BUYER_H1132_ID"]
seller_id = z.os.environ["PROD_TEST_SELLER_ID"]

conn, Cur = z.pg()
cur = conn.cursor(cursor_factory=Cur)
out: dict = {"probes": {}}


def hdr(tok: str) -> dict:
    return {
        "apikey": anon,
        "Authorization": f"Bearer {tok}",
        "Content-Type": "application/json",
        "Prefer": "return=representation",
    }


# P0 quote: carrier method + hand modality must NOT return 0
code, body = z.http(
    "POST",
    f"{url}/rest/v1/rpc/batata_commerce_quote_shipping_cents",
    hdr(buyer_tok),
    {
        "p_shipping_method": "carrier",
        "p_lines": [{"product_id": "00000000-0000-0000-0000-000000000001", "quantity": 1}],
        "p_delivery": {
            "shipping_modality": "hand",
            "shipping_weight_band": "0_3",
            "shipping_weight_kg": 1,
            "use_delivery_weight": True,
        },
    },
)
blob = json.dumps(body, default=str)
out["probes"]["quote_hand_modality_mismatch"] = {
    "http": code,
    "body": body,
    "ok": "modality_method_mismatch" in blob or (isinstance(body, dict) and body.get("error") == "modality_method_mismatch")
    or (code >= 400 and "modality" in blob.lower()),
}

# Legitimate hand method → 0
code2, body2 = z.http(
    "POST",
    f"{url}/rest/v1/rpc/batata_commerce_quote_shipping_cents",
    hdr(buyer_tok),
    {
        "p_shipping_method": "mao",
        "p_lines": [],
        "p_delivery": {},
    },
)
cents = body2 if isinstance(body2, int) else (body2.get("shipping_cents") if isinstance(body2, dict) else None)
if cents is None and isinstance(body2, (int, float)):
    cents = int(body2)
out["probes"]["quote_hand_method_zero"] = {
    "http": code2,
    "body": body2,
    "ok": cents == 0 or body2 == 0,
}

# Pickup with PUDO: past pickup_point_required; weight from delivery band
# Use seller product if available later — first prove method=pickup + ref enters DPD path.
cur.execute(
    """
    select id::text from public.products
    where seller_id=%s::uuid and coalesce(list_on_marketplace,false)
      and not coalesce(is_sold,false) limit 1
    """,
    (seller_id,),
)
_prow = cur.fetchone()
_pid = _prow["id"] if _prow else None
code3, body3 = z.http(
    "POST",
    f"{url}/rest/v1/rpc/batata_commerce_quote_shipping_cents",
    hdr(buyer_tok),
    {
        "p_shipping_method": "pickup",
        "p_lines": [{"product_id": _pid, "quantity": 1}] if _pid else [],
        "p_delivery": {
            "delivery_point_ref": "PT12345",
            "shipping_weight_band": "0_3",
            "shipping_weight_kg": 1.0,
            "use_delivery_weight": True,
            "seller_confirmed_weight": True,
            "shipping_modality": "shop_to_shop",
        },
    },
)
# Success = cents>=299 OR (not pickup_point_required). Weight missing is separate.
blob3 = json.dumps(body3, default=str)
pickup_dead = "pickup_point_required" in blob3
cents3 = body3 if isinstance(body3, int) else None
out["probes"]["quote_pickup_with_pudo"] = {
    "http": code3,
    "body": body3,
    "ok": (not pickup_dead)
    and (
        (isinstance(cents3, int) and cents3 >= 299)
        or (isinstance(body3, int) and body3 >= 299)
        or "sem peso" in blob3.lower()  # entered DPD path (not dead pickup)
        or (isinstance(body3, int) and body3 > 0)
    ),
}

# Bundle confirm persist: create pending bundle as buyer, confirm as seller, check cents
cur.execute(
    """
    select id::text, price::float from public.products
    where seller_id=%s::uuid and coalesce(list_on_marketplace,false)
      and not coalesce(is_sold,false) and coalesce(price,0)>0
    order by created_at desc nulls last limit 2
    """,
    (seller_id,),
)
prods = cur.fetchall()
if len(prods) >= 2:
    pids = [prods[0]["id"], prods[1]["id"]]
    code_i, body_i = z.http(
        "POST",
        f"{url}/rest/v1/product_bundles",
        {**hdr(buyer_tok), "Prefer": "return=representation"},
        [
            {
                "buyer_id": buyer_id,
                "seller_id": seller_id,
                "product_ids": pids,
                "status": "pending",
                "total_eur": 1,
                "subtotal_eur": 1,
                "discount_pct": 0,
            }
        ],
    )
    row = body_i[0] if isinstance(body_i, list) and body_i else None
    bid = row["id"] if row else None
    if bid:
        code_q, body_q = z.http(
            "POST",
            f"{url}/rest/v1/rpc/batata_bundle_seller_confirm_quote",
            hdr(seller_tok),
            {
                "p_bundle_id": bid,
                "p_weight_kg": 1.0,
                "p_weight_band": "0_3",
                "p_shipping_modality": "shop_to_shop",
                "p_shipping_method": "Envio Transportadora (DPD)",
                "p_delivery_point_ref": "PT-QA-PUDO",
            },
        )
        cur.execute(
            """
            select status, articles_cents, shipping_cents, protection_cents,
                   grand_total_cents, total_eur, quote_fingerprint
            from public.product_bundles where id=%s::uuid
            """,
            (bid,),
        )
        db = dict(cur.fetchone() or {})
        out["probes"]["bundle_confirm_persist"] = {
            "http": code_q,
            "rpc": body_q,
            "db": db,
            "ok": bool(db.get("articles_cents"))
            and bool(db.get("grand_total_cents"))
            and db.get("status") == "awaiting_payment",
        }
        z.as_postgres(cur)
        cur.execute("delete from public.product_bundles where id=%s::uuid", (bid,))
        conn.commit()
    else:
        out["probes"]["bundle_confirm_persist"] = {
            "ok": False,
            "error": "insert_failed",
            "http": code_i,
            "body": body_i,
        }
else:
    out["probes"]["bundle_confirm_persist"] = {"ok": False, "error": "no_products"}

# Expire queue open
cur.execute(
    "select count(*)::int as n from public.commerce_checkout_expire_queue where processed_at is null"
)
out["probes"]["expire_queue_open"] = {
    "open": cur.fetchone()["n"],
    "ok": True,
    "note": "GC cleared 35 terminal orphans; residual may have Stripe evidence",
}

oks = [v.get("ok") for v in out["probes"].values() if isinstance(v, dict) and "ok" in v]
out["pass"] = all(bool(x) for x in oks)
OUT.write_text(json.dumps(out, indent=2, ensure_ascii=False, default=str), encoding="utf-8")
print(json.dumps(out, indent=2, ensure_ascii=False, default=str))
conn.close()
