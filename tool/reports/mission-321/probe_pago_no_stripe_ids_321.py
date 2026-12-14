#!/usr/bin/env python3
"""LM-01221 — pago orders without Stripe IDs (beyond known orphan)."""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\pago_no_stripe_ids_321.json"
)

conn, where = connect()
cur = conn.cursor()
cur.execute(
    """
    select id::text, status, payment_method, created_at::text,
           stripe_payment_intent_id, stripe_checkout_session_id
    from public.orders
    where status::text ilike '%pago%'
      and coalesce(payment_method,'') ilike '%stripe%'
      and coalesce(stripe_payment_intent_id,'') not like 'pi_%'
      and coalesce(stripe_checkout_session_id,'') not like 'cs_%'
    order by created_at desc
    limit 50
    """
)
rows = [
    {
        "id": r[0],
        "status": r[1],
        "pm": r[2],
        "created": r[3],
        "pi": r[4],
        "cs": r[5],
    }
    for r in cur.fetchall()
]
# non-stripe pago without ids is OK (mbway/hand)
cur.execute(
    """
    select payment_method, count(*)::int
    from public.orders
    where status::text ilike '%pago%'
      and coalesce(stripe_payment_intent_id,'') not like 'pi_%'
      and coalesce(stripe_checkout_session_id,'') not like 'cs_%'
      and created_at > now() - interval '180 days'
    group by 1 order by 2 desc
    """
)
by_pm = {str(r[0]): r[1] for r in cur.fetchall()}
conn.close()
out = {
    "where": where,
    "stripe_pago_no_ids": rows,
    "n": len(rows),
    "pago_no_ids_by_pm_180d": by_pm,
}
OUT.write_text(json.dumps(out, indent=2), encoding="utf-8")
print(json.dumps(out, indent=2)[:3000])
