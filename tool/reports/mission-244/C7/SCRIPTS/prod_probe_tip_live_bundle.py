"""243-C7 — tip LIVE sticky static+RPC; bundle confirm underpay gate."""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(__file__).resolve().parents[1] / "PROVAS" / "NOVEL"
ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")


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


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    out: dict = {}

    tip = (ROOT / "supabase/functions/create-live-tip-checkout/index.ts").read_text(
        encoding="utf-8"
    )
    # Extract livemode / key mode checks
    hits = []
    for pat in (
        r".{0,80}livemode.{0,120}",
        r".{0,80}sk_live.{0,80}",
        r".{0,80}sk_test.{0,80}",
        r".{0,80}STRIPE_SECRET.{0,100}",
        r".{0,60}test.?mode.{0,80}",
        r".{0,60}live.?mode.{0,80}",
    ):
        for m in re.finditer(pat, tip, re.I | re.S):
            hits.append(m.group(0).replace("\n", " ")[:200])
            if len(hits) > 20:
                break
    out["tip_edge_mode_hits"] = hits[:20]

    settle = None
    conn, where = connect()
    cur = conn.cursor()
    out["host"] = where
    settle = fndef(cur, "batata_settle_live_tip_from_stripe")
    out["settle_mode_bits"] = {
        "livemode": "livemode" in settle.lower(),
        "verified_op": "batata_stripe_has_verified_op" in settle,
        "service_gate": "forbidden_tip_settle" in settle,
        "cs_prefix": "cs_" in settle,
    }

    # has_verified_op body
    hasv = fndef(cur, "batata_stripe_has_verified_op")
    Path(OUT / "def_has_verified_op.sql").write_text(hasv, encoding="utf-8")
    out["has_verified"] = {
        "len": len(hasv),
        "livemode": "livemode" in hasv.lower(),
        "snip": hasv[:900],
    }

    # Bundle confirm: fail-closed underpay present?
    conf = fndef(cur, "batata_bundle_seller_confirm_quote")
    Path(OUT / "def_bundle_seller_confirm_quote.sql").write_text(conf, encoding="utf-8")
    out["bundle_confirm"] = {
        "fail_closed_underpay": "underpay" in conf.lower()
        or "hostile" in conf.lower()
        or "catalog" in conf.lower(),
        "uses_total_eur_direct": "total_eur" in conf
        and "articles_cents" in conf,
        "snip_money": None,
    }
    i = conf.lower().find("total_eur")
    if i >= 0:
        out["bundle_confirm"]["snip_money"] = conf[max(0, i - 100) : i + 350]

    # Carrier without modality → defaults S2H (overcharge vs intended S2S)
    cur.execute(
        """
        select id::text from public.products
        where shipping_weight_kg between 0.5 and 2.5
          and coalesce(list_on_marketplace,false) and coalesce(quantity,0)>0
        limit 1
        """
    )
    light = cur.fetchone()
    if light:
        lines = [{"product_id": light[0], "quantity": 1}]
        try:
            cur.execute(
                "select public.batata_commerce_quote_shipping_cents(%s,%s::jsonb,%s::jsonb)",
                ("carrier", json.dumps(lines), "{}"),
            )
            bare = cur.fetchone()[0]
        except Exception as e:
            conn.rollback()
            bare = str(e)[:100]
        try:
            cur.execute(
                "select public.batata_commerce_quote_shipping_cents(%s,%s::jsonb,%s::jsonb)",
                (
                    "carrier",
                    json.dumps(lines),
                    json.dumps(
                        {
                            "shipping_modality": "shop_to_shop",
                            "delivery_point_ref": "P",
                        }
                    ),
                ),
            )
            s2s = cur.fetchone()[0]
        except Exception as e:
            conn.rollback()
            s2s = str(e)[:100]
        out["carrier_default_modality"] = {
            "bare_no_delivery": bare,
            "explicit_s2s": s2s,
            "delta": (bare - s2s)
            if isinstance(bare, int) and isinstance(s2s, int)
            else None,
            "note": "bare defaults shop_to_home per quote CASE else branch",
        }

    # Quote pickup routing gap summary
    out["pickup_routing_gap"] = {
        "issue": "method pickup never matches %dpd%|%carrier%|%envio%|%transportadora% so never reads delivery_point_ref; shipping_cents always raises pickup_point_required",
        "severity": "use method containing dpd/carrier/envio + modality shop_to_shop + ref",
        "helpers_is_pickup_unused_by_quote": "is_pickup" not in fndef(
            cur, "batata_commerce_quote_shipping_cents"
        ),
    }

    path = OUT / "probe_tip_live_bundle.json"
    path.write_text(json.dumps(out, indent=2, ensure_ascii=False, default=str), encoding="utf-8")
    print(json.dumps(out, indent=2, ensure_ascii=False, default=str)[:10000])
    conn.close()


if __name__ == "__main__":
    main()
