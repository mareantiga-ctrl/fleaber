#!/usr/bin/env python3
"""LM-01323 — S2H pago sem morada population + whether guards exist."""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\s2h_no_address_321.json"
)


def main() -> int:
    conn, where = connect()
    out = {"where": where}
    with conn.cursor() as cur:
        cur.execute(
            """
            select column_name from information_schema.columns
            where table_schema='public' and table_name='orders'
              and (
                column_name ilike '%deliver%'
                or column_name ilike '%ship%'
                or column_name ilike '%modal%'
                or column_name in ('status','payment_method','created_at','id')
              )
            order by 1
            """
        )
        out["cols"] = [r[0] for r in cur.fetchall()]
        cols = set(out["cols"])
        # Build query dynamically
        line1 = "delivery_line1" if "delivery_line1" in cols else None
        sm = "shipping_method" if "shipping_method" in cols else (
            "delivery_method" if "delivery_method" in cols else None
        )
        modality = "shipping_modality" if "shipping_modality" in cols else (
            "fulfillment_modality" if "fulfillment_modality" in cols else None
        )
        out["used"] = {"line1": line1, "sm": sm, "modality": modality}
        if not line1:
            out["error"] = "no delivery_line1"
            OUT.write_text(json.dumps(out, indent=2), encoding="utf-8")
            print(json.dumps(out, indent=2))
            return 0

        filters = [
            "status::text ilike '%pago%'",
            f"nullif(trim(coalesce({line1},'')),'') is null",
            "created_at > now() - interval '180 days'",
        ]
        home_pred_parts = []
        if sm:
            home_pred_parts.append(
                f"(coalesce({sm},'') ilike '%home%' or coalesce({sm},'') ilike '%casa%' "
                f"or coalesce({sm},'') ilike '%s2h%' or coalesce({sm},'') ilike '%morada%' "
                f"or coalesce({sm},'') ilike '%dpd%' or coalesce({sm},'') = 'carrier')"
            )
        if modality:
            home_pred_parts.append(
                f"(coalesce({modality},'') ilike '%home%' or coalesce({modality},'') ilike '%s2h%' "
                f"or coalesce({modality},'') ilike '%casa%')"
            )
        if home_pred_parts:
            filters.append("(" + " or ".join(home_pred_parts) + ")")

        sql = f"""
            select id, status, created_at,
                   {sm or "null::text"} as sm,
                   {modality or "null::text"} as modality,
                   {line1}
            from public.orders
            where {" and ".join(filters)}
            order by created_at desc
            limit 30
        """
        cur.execute(sql)
        names = [d[0] for d in cur.description]
        out["rows"] = [
            {names[i]: (str(r[i]) if r[i] is not None else None) for i in range(len(names))}
            for r in cur.fetchall()
        ]
        out["n"] = len(out["rows"])

        # Check if delivery guard trigger exists
        cur.execute(
            """
            select tgname from pg_trigger
            where tgrelid='public.orders'::regclass and not tgisinternal
              and (tgname ilike '%deliver%' or tgname ilike '%address%' or tgname ilike '%shipping%')
            order by 1
            """
        )
        out["order_delivery_triggers"] = [r[0] for r in cur.fetchall()]
    conn.close()
    OUT.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
    print(json.dumps(out, indent=2, default=str)[:4500])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
