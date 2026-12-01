"""243-C7 Subagente C — portes, DPD, mão, Pickup (cego)."""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(__file__).resolve().parents[1] / "PROVAS" / "C"


def fndef(cur, name: str) -> str:
    cur.execute(
        """
        select pg_get_functiondef(p.oid)
        from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and p.proname=%s
        order by p.oid desc limit 1
        """,
        (name,),
    )
    row = cur.fetchone()
    return row[0] if row else ""


def try_quote(cur, conn, method, lines, delivery):
    try:
        cur.execute(
            "select public.batata_commerce_quote_shipping_cents(%s,%s::jsonb,%s::jsonb)",
            (method, json.dumps(lines), json.dumps(delivery)),
        )
        return {"cents": cur.fetchone()[0]}
    except Exception as e:
        conn.rollback()
        return {"error": str(e).split("\n")[0][:200]}


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    conn, where = connect()
    cur = conn.cursor()
    out: dict = {"domain": "C", "host": where}

    quote = fndef(cur, "batata_commerce_quote_shipping_cents")
    Path(OUT / "def_quote_shipping.sql").write_text(quote, encoding="utf-8")
    out["quote"] = {
        "len": len(quote),
        "has_is_hand": "is_hand" in quote or "batata_shipping_method_is_hand" in quote,
        "has_is_pickup": "is_pickup" in quote or "batata_shipping_method_is_pickup" in quote,
        "pickup_point_required": "pickup_point_required" in quote,
        "hand_early_return": "return 0" in quote,
    }

    # Helper fns hand/pickup
    for name in (
        "batata_shipping_method_is_hand",
        "batata_shipping_method_is_pickup",
        "batata_commerce_shipping_cents",
    ):
        body = fndef(cur, name)
        out[f"helper_{name}"] = {
            "exists": bool(body),
            "snip": (body or "")[:500],
        }
        if body:
            Path(OUT / f"def_{name}.sql").write_text(body, encoding="utf-8")

    # Products
    cur.execute(
        """
        select id::text, shipping_weight_kg from public.products
        where coalesce(list_on_marketplace,false)=true
          and coalesce(quantity,0)>0 and shipping_weight_kg is null
        limit 1
        """
    )
    wl = cur.fetchone()
    cur.execute(
        """
        select id::text, shipping_weight_kg from public.products
        where coalesce(list_on_marketplace,false)=true
          and coalesce(quantity,0)>0 and shipping_weight_kg >= 5
        limit 1
        """
    )
    hv = cur.fetchone()
    out["skus"] = {
        "weightless": wl[0] if wl else None,
        "heavy": {"id": hv[0], "kg": float(hv[1])} if hv else None,
    }

    s2s = {"shipping_modality": "shop_to_shop", "delivery_point_ref": "PUDO_QA_243"}
    s2h = {"shipping_modality": "shop_to_home"}
    methods = [
        "pickup",
        "Pickup",
        "levantamento",
        "hand",
        "mão",
        "entrega em mão",
        "carrier",
        "DPD",
        "Envio Transportadora (DPD)",
        "transportadora",
    ]

    if hv:
        lines = [{"product_id": hv[0], "quantity": 1}]
        out["heavy_matrix"] = {}
        for m in methods:
            out["heavy_matrix"][m] = {
                "bare": try_quote(cur, conn, m, lines, {}),
                "s2s": try_quote(cur, conn, m, lines, s2s),
                "s2h": try_quote(cur, conn, m, lines, s2h),
            }

    if wl:
        lines = [{"product_id": wl[0], "quantity": 1}]
        out["weightless_matrix"] = {}
        for m in ("pickup", "hand", "carrier", "DPD", "levantamento"):
            out["weightless_matrix"][m] = {
                "bare": try_quote(cur, conn, m, lines, {}),
                "s2s": try_quote(cur, conn, m, lines, s2s),
            }

    # Override spoof
    if hv:
        out["override_spoof"] = try_quote(
            cur,
            conn,
            "carrier",
            [{"product_id": hv[0], "quantity": 1}],
            {"shipping_cents_override": "1", "shipping_modality": "shop_to_shop",
             "delivery_point_ref": "X"},
        )
        out["weight_spoof_flags"] = try_quote(
            cur,
            conn,
            "carrier",
            [{"product_id": hv[0], "quantity": 1}],
            {
                "shipping_modality": "shop_to_shop",
                "delivery_point_ref": "X",
                "shipping_weight_kg": "0.1",
                "seller_confirmed_weight": True,
                "use_delivery_weight": True,
            },
        )

    # dpd_service CHECK / hand inconsistency on orders
    try:
        cur.execute(
            """
            select conname, pg_get_constraintdef(oid)
            from pg_constraint
            where conrelid = 'public.orders'::regclass
              and contype = 'c'
              and pg_get_constraintdef(oid) ilike '%dpd%'
            """
        )
        out["orders_dpd_checks"] = [
            {"name": r[0], "def": r[1][:300]} for r in cur.fetchall()
        ]
    except Exception as e:
        conn.rollback()
        out["orders_dpd_checks"] = {"error": str(e)[:200]}

    # Paid orders with ship 0 but carrier-like method
    cur.execute(
        """
        select left(id::text,8), shipping_method, shipping_cents_charged,
               amount_paid_cents, status
        from public.orders
        where coalesce(amount_paid_cents,0) > 0
          and coalesce(shipping_cents_charged,0) = 0
          and lower(coalesce(shipping_method,'')) similar to '%(dpd|carrier|transportadora|pickup)%'
        order by created_at desc nulls last
        limit 15
        """
    )
    out["paid_zero_ship_suspicious"] = [
        {
            "oid": r[0],
            "method": r[1],
            "ship": r[2],
            "paid": r[3],
            "status": r[4],
        }
        for r in cur.fetchall()
    ]

    path = OUT / "probe_C.json"
    path.write_text(json.dumps(out, indent=2, ensure_ascii=False, default=str), encoding="utf-8")
    print(json.dumps(out, indent=2, ensure_ascii=False, default=str)[:10000])
    conn.close()


if __name__ == "__main__":
    main()
