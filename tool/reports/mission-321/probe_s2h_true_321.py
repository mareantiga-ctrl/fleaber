#!/usr/bin/env python3
"""LM-01323 true S2H (shop_to_home) pago without home address fields."""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\s2h_true_no_address_321.json"
)

conn, where = connect()
cur = conn.cursor()
cur.execute(
    """
    select id, status, created_at, shipping_method, shipping_modality,
           delivery_line1, delivery_postal_code, delivery_city,
           delivery_point_ref, delivery_point_label
    from public.orders
    where status::text ilike '%pago%'
      and created_at > now() - interval '180 days'
      and (
        coalesce(shipping_modality,'') ilike '%shop_to_home%'
        or coalesce(shipping_modality,'') in ('s2h','home','casa','morada')
        or coalesce(shipping_method,'') ilike '%casa%'
        or coalesce(shipping_method,'') ilike '%morada%'
        or coalesce(shipping_method,'') ilike '%home%'
      )
      and nullif(trim(coalesce(delivery_line1,'')),'') is null
    order by created_at desc
    limit 40
    """
)
names = [d[0] for d in cur.description]
rows = [
    {names[i]: (str(r[i]) if r[i] is not None else None) for i in range(len(names))}
    for r in cur.fetchall()
]
# Also count with point_ref present (locker) vs truly empty
empty_all = [
    r
    for r in rows
    if not r.get("delivery_point_ref") and not r.get("delivery_point_label")
]
out = {
    "where": where,
    "n_s2h_no_line1": len(rows),
    "n_truly_empty_address": len(empty_all),
    "sample": rows[:15],
    "empty_sample": empty_all[:10],
}
# Check live guard function for home address
cur.execute(
    """
    select p.proname
    from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public'
      and (
        p.proname ilike '%delivery%guard%'
        or p.proname ilike '%checkout%delivery%'
        or p.proname = 'batata_checkout_attempt_delivery_guard'
      )
    order by 1
    """
)
out["guard_fns"] = [r[0] for r in cur.fetchall()]
if "batata_checkout_attempt_delivery_guard" in out["guard_fns"]:
    cur.execute(
        "select pg_get_functiondef('public.batata_checkout_attempt_delivery_guard()'::regprocedure)"
    )
    body = cur.fetchone()[0]
    out["guard_mentions_line1"] = "delivery_line1" in body
    out["guard_mentions_s2h"] = "shop_to_home" in body or "s2h" in body
conn.close()
OUT.write_text(json.dumps(out, indent=2), encoding="utf-8")
print(json.dumps(out, indent=2)[:4000])
