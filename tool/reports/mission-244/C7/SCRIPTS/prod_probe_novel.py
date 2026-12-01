"""243-C7 — novel paths: pickup+ref, bundle total_eur, tip pending, seal, LIVE."""
from __future__ import annotations

import json
import sys
import uuid
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(__file__).resolve().parents[1] / "PROVAS" / "NOVEL"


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


def grants(cur, name: str):
    cur.execute(
        """
        select grantee from information_schema.routine_privileges
        where routine_schema='public' and routine_name=%s and privilege_type='EXECUTE'
        """,
        (name,),
    )
    return sorted({r[0] for r in cur.fetchall()})


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    conn, where = connect()
    cur = conn.cursor()
    out: dict = {"host": where}

    cur.execute(
        """
        select id::text, shipping_weight_kg from public.products
        where shipping_weight_kg >= 5 and coalesce(list_on_marketplace,false)
          and coalesce(quantity,0)>0 limit 1
        """
    )
    hv = cur.fetchone()
    pid = hv[0]
    lines = [{"product_id": pid, "quantity": 1}]

    # Pickup variants with ref
    variants = []
    for method, delivery in [
        ("pickup", {"delivery_point_ref": "PUDO243"}),
        ("pickup", {"shipping_modality": "shop_to_shop", "delivery_point_ref": "PUDO243"}),
        ("Envio DPD", {"shipping_modality": "shop_to_shop", "delivery_point_ref": "PUDO243"}),
        ("carrier", {"shipping_modality": "shop_to_shop", "delivery_point_ref": "PUDO243"}),
        ("pickup", {"shipping_modality": "shop_to_shop", "delivery_point_ref": "PUDO243",
                     "delivery_point_provider": "dpd"}),
        ("levantamento", {"delivery_point_ref": "PUDO243", "shipping_modality": "shop_to_shop"}),
    ]:
        try:
            cur.execute(
                "select public.batata_commerce_quote_shipping_cents(%s,%s::jsonb,%s::jsonb)",
                (method, json.dumps(lines), json.dumps(delivery)),
            )
            variants.append({"method": method, "delivery": delivery, "cents": cur.fetchone()[0]})
        except Exception as e:
            conn.rollback()
            variants.append(
                {"method": method, "delivery": delivery, "error": str(e).split("\n")[0][:180]}
            )
    out["pickup_ref_variants"] = variants

    # is_hand / is_pickup truth table
    tt = []
    for m in (
        "pickup",
        "levantamento",
        "hand",
        "mão",
        "carrier",
        "dpd_pickup",
        "shop_to_shop",
        "Envio Transportadora (DPD)",
    ):
        cur.execute(
            "select public.batata_shipping_method_is_hand(%s), public.batata_shipping_method_is_pickup(%s)",
            (m, m),
        )
        h, p = cur.fetchone()
        tt.append({"m": m, "hand": h, "pickup": p})
    out["hand_pickup_truth"] = tt

    # Bundle trigger — can buyer set total_eur low?
    bundle_guard = fndef(cur, "batata_product_bundles_guard_money")
    if not bundle_guard:
        cur.execute(
            """
            select p.proname from pg_proc p
            join pg_namespace n on n.oid=p.pronamespace
            where n.nspname='public' and (
              p.proname ilike '%bundle%guard%' or p.proname ilike '%bundles_guard%'
            )
            order by 1
            """
        )
        out["bundle_guard_names"] = [r[0] for r in cur.fetchall()]
        for n in out["bundle_guard_names"][:5]:
            body = fndef(cur, n)
            if body:
                Path(OUT / f"def_{n}.sql").write_text(body, encoding="utf-8")
                out[f"bundle_{n}_snip"] = body[:800]
    else:
        Path(OUT / "def_bundle_money.sql").write_text(bundle_guard, encoding="utf-8")

    # Confirm quote function after 242
    cq = fndef(cur, "batata_bundle_confirm_quote")
    if not cq:
        cur.execute(
            """
            select p.proname from pg_proc p join pg_namespace n on n.oid=p.pronamespace
            where n.nspname='public' and p.proname ilike '%bundle%quote%'
            order by 1
            """
        )
        out["bundle_quote_fns"] = [r[0] for r in cur.fetchall()]
        for n in out.get("bundle_quote_fns") or []:
            body = fndef(cur, n)
            Path(OUT / f"def_{n}.sql").write_text(body, encoding="utf-8")
            out[f"snip_{n}"] = body[:600]
    else:
        out["confirm_quote_len"] = len(cq)

    # Tip pending: create without live broadcast + settle still blocked
    tip_p = fndef(cur, "batata_create_live_tip_pending")
    out["tip_pending"] = {
        "grants": grants(cur, "batata_create_live_tip_pending"),
        "broadcast": "broadcast" in tip_p.lower(),
        "hub": "hub_published" in tip_p,
        "ended_ok_comment": "ended" in tip_p.lower() or "Extra A" in tip_p,
    }

    # Seal ACL
    seal = fndef(cur, "batata_commerce_seal_attempt_orders_shipping")
    out["seal"] = {
        "grants": grants(cur, "batata_commerce_seal_attempt_orders_shipping"),
        "auth_uid": "auth.uid()" in seal,
        "buyer_check": "buyer_id" in seal and "auth.uid()" in seal,
    }

    # Override behavior
    try:
        cur.execute("select set_config('request.jwt.claim.role','authenticated',true)")
        cur.execute(
            "select public.batata_commerce_quote_shipping_cents(%s,%s::jsonb,%s::jsonb)",
            (
                "carrier",
                json.dumps(lines),
                json.dumps(
                    {
                        "shipping_modality": "shop_to_shop",
                        "delivery_point_ref": "X",
                        "shipping_cents_override": "1",
                    }
                ),
            ),
        )
        out["override_auth"] = {"cents": cur.fetchone()[0]}
    except Exception as e:
        conn.rollback()
        out["override_auth"] = {"error": str(e).split("\n")[0][:200]}

    # Guest residual
    out["guest"] = {
        "create_grants": grants(cur, "batata_commerce_guest_session_create"),
    }

    # Recent attempt with ship 0 — hand or underpay?
    cur.execute(
        """
        select left(id::text,8), shipping_method, shipping_cents, total_cents, items_cents,
               protection_fee_cents, status
        from public.commerce_checkout_attempts
        where shipping_cents = 0 and coalesce(total_cents,0) > 0
        order by created_at desc nulls last
        limit 8
        """
    )
    out["attempts_ship0"] = [
        {
            "aid": r[0],
            "method": r[1],
            "ship": r[2],
            "total": r[3],
            "items": r[4],
            "prot": r[5],
            "status": r[6],
        }
        for r in cur.fetchall()
    ]

    # CPI source: pickupBlocked present?
    cpi = Path(
        r"C:\Users\Casa\Desktop\Fleaber\fleaber\supabase\functions\create-payment-intent\index.ts"
    ).read_text(encoding="utf-8")
    out["cpi_static"] = {
        "pickupBlocked": "pickupBlocked" in cpi,
        "hand_includes_pickup": '"pickup"' in cpi
        and "handExact" in cpi
        and cpi.find('"pickup"') < cpi.find("pickupBlocked") + 500,  # rough
        "bundle_total_eur_guard": "hostile total_eur" in cpi
        or "row_total_eur" in cpi
        or "bundlePayable" in cpi,
    }

    # Tip edge LIVE sticky — static
    tip_edge = Path(
        r"C:\Users\Casa\Desktop\Fleaber\fleaber\supabase\functions\create-live-tip-checkout\index.ts"
    )
    if tip_edge.exists():
        te = tip_edge.read_text(encoding="utf-8")
        out["tip_edge"] = {
            "livemode": "livemode" in te.lower(),
            "sk_live_check": "sk_live" in te,
            "sk_test_check": "sk_test" in te,
            "stripe_mode": "STRIPE" in te and "mode" in te.lower(),
        }

    path = OUT / "probe_novel.json"
    path.write_text(json.dumps(out, indent=2, ensure_ascii=False, default=str), encoding="utf-8")
    print(json.dumps(out, indent=2, ensure_ascii=False, default=str)[:11000])
    conn.close()


if __name__ == "__main__":
    main()
