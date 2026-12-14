#!/usr/bin/env python3
"""LM-00798: commission liquidate vs protection_fee charged at pay."""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\commission_align_321.json"
)

conn, where = connect()
cur = conn.cursor()
out = {"where": where}

cur.execute(
    """
    select pg_get_functiondef(p.oid)
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='batata_order_commission_amount'
    """
)
out["commission_amount_def"] = (cur.fetchone() or [""])[0][:2000]

cur.execute(
    """
    select pg_get_functiondef(p.oid)
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='batata_commerce_protection_fee_cents'
    """
)
row = cur.fetchone()
out["protection_fee_def"] = (row[0][:2000] if row else None)

# Compare fleaber_commissions vs order protection / totals for recent liquidated
cur.execute(
    """
    select
      o.id::text,
      o.status::text,
      o.amount_paid_cents,
      public.batata_order_amount(o) as order_amount,
      public.batata_order_commission_amount(public.batata_order_amount(o)) as commission_calc,
      c.amount as commission_recorded,
      c.source
    from public.fleaber_commissions c
    join public.orders o on o.id = c.order_id
    order by c.created_at desc nulls last
    limit 25
    """
)
rows = []
mism = 0
for r in cur.fetchall():
    rec = {
        "order_id": r[0],
        "status": r[1],
        "amount_paid_cents": r[2],
        "order_amount": float(r[3]) if r[3] is not None else None,
        "commission_calc": float(r[4]) if r[4] is not None else None,
        "commission_recorded": float(r[5]) if r[5] is not None else None,
        "source": r[6],
    }
    if (
        rec["commission_calc"] is not None
        and rec["commission_recorded"] is not None
        and abs(rec["commission_calc"] - rec["commission_recorded"]) > 0.02
    ):
        mism += 1
        rec["mismatch"] = True
    rows.append(rec)
out["recent_commissions"] = rows
out["calc_vs_recorded_mismatches"] = mism

# orders with protection_fee_cents col?
cur.execute(
    """
    select column_name from information_schema.columns
    where table_schema='public' and table_name='orders'
      and column_name ilike '%protection%'
    """
)
out["order_protection_cols"] = [r[0] for r in cur.fetchall()]

cur.execute(
    """
    select column_name from information_schema.columns
    where table_schema='public' and table_name='commerce_checkout_attempts'
      and column_name ilike '%protection%'
    """
)
out["attempt_protection_cols"] = [r[0] for r in cur.fetchall()]

# Sample attempts protection vs commission on linked order
cur.execute(
    """
    select
      a.id::text,
      a.protection_fee_cents,
      a.total_cents,
      o.id::text as order_id,
      c.amount as commission_eur,
      c.source
    from public.commerce_checkout_attempts a
    left join public.orders o on o.checkout_attempt_id = a.id
    left join public.fleaber_commissions c on c.order_id = o.id
    where a.protection_fee_cents is not null
      and a.protection_fee_cents > 0
      and a.status = 'payment_succeeded'
    order by a.created_at desc nulls last
    limit 20
    """
)
samples = []
cents_mism = 0
for r in cur.fetchall():
    prot_cents = int(r[1] or 0)
    comm_eur = float(r[4]) if r[4] is not None else None
    item = {
        "attempt": r[0],
        "protection_fee_cents": prot_cents,
        "total_cents": r[2],
        "order_id": r[3],
        "commission_eur": comm_eur,
        "source": r[5],
    }
    if comm_eur is not None:
        # commission stored as euros; protection as cents
        if abs(comm_eur * 100 - prot_cents) > 2:
            cents_mism += 1
            item["prot_vs_comm_mismatch"] = True
    samples.append(item)
out["attempt_vs_commission"] = samples
out["protection_cents_vs_commission_eur_mismatches"] = cents_mism

conn.close()
OUT.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
print(
    json.dumps(
        {
            "mism_calc": mism,
            "mism_prot": cents_mism,
            "n_comm": len(rows),
            "n_samp": len(samples),
            "order_prot_cols": out["order_protection_cols"],
            "commission_def_head": (out["commission_amount_def"] or "")[:500],
            "protection_def_head": (out["protection_fee_def"] or "")[:500],
            "samples": samples[:5],
            "recent": rows[:5],
        },
        indent=2,
        default=str,
    )
)
