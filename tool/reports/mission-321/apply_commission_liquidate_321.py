#!/usr/bin/env python3
"""Apply LM-00798 commission liquidate fix to PROD via CredMan."""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

SQL = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\supabase\migrations\20261214123000_c1_321_commission_prefer_protection_fee_batata.sql"
).read_text(encoding="utf-8")
OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\commission_liquidate_apply_321.json"
)

conn, where = connect()
cur = conn.cursor()
out = {"where": where}
try:
    cur.execute(SQL)
    conn.commit()
    out["applied"] = True
except Exception as e:
    conn.rollback()
    out["applied"] = False
    out["error"] = str(e)
    OUT.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(json.dumps(out, indent=2))
    raise

# Verify preferred path for sample with known mismatch
cur.execute(
    """
    select pg_get_functiondef(p.oid)
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='batata_record_fleaber_commission_on_liquidate'
    """
)
defn = cur.fetchone()[0]
out["uses_protection_fee_cents"] = "protection_fee_cents" in defn
out["mentions_lm00798"] = "LM-00798" in (defn or "")

# Dry compute: for orders with attempt, preferred cents vs reverse
cur.execute(
    """
    select
      o.id::text,
      a.protection_fee_cents,
      round((a.protection_fee_cents::numeric)/100.0, 2) as preferred_eur,
      public.batata_order_commission_amount(public.batata_order_amount(o)) as reverse_eur,
      c.amount as recorded_eur
    from public.orders o
    join public.commerce_checkout_attempts a on a.id = o.checkout_attempt_id
    left join public.fleaber_commissions c on c.order_id = o.id
    where coalesce(a.protection_fee_cents,0) > 0
      and o.status::text in ('pago','enviado','entregue','concluido')
    order by o.created_at desc nulls last
    limit 15
    """
)
samples = []
for r in cur.fetchall():
    samples.append(
        {
            "order_id": r[0],
            "prot_cents": r[1],
            "preferred_eur": float(r[2]) if r[2] is not None else None,
            "reverse_eur": float(r[3]) if r[3] is not None else None,
            "recorded_eur": float(r[4]) if r[4] is not None else None,
            "preferred_eq_reverse": (
                r[2] is not None and r[3] is not None and abs(float(r[2]) - float(r[3])) < 0.02
            ),
        }
    )
out["dry_samples"] = samples
out["n_preferred_differs_from_reverse"] = sum(
    1 for s in samples if s["preferred_eur"] is not None and not s["preferred_eq_reverse"]
)

conn.close()
OUT.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
print(json.dumps(out, indent=2, default=str)[:4000])
