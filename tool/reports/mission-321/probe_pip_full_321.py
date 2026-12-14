#!/usr/bin/env python3
"""Dump full batata_lrr_payment_in_progress + commission RPC presence."""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\pip_full_321.sql.txt"
)
OUTJ = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\dinheiro_commission_321.json"
)

conn, where = connect()
cur = conn.cursor()

cur.execute(
    """
    select pg_get_functiondef(p.oid)
    from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='batata_lrr_payment_in_progress'
    """
)
defn = cur.fetchone()[0]
OUT.write_text(defn, encoding="utf-8")
print("wrote", OUT, "len", len(defn))
# locate notes-only path
for i, line in enumerate(defn.splitlines(), 1):
    if "notes" in line.lower() or "stripe_checkout" in line.lower():
        print(f"{i}: {line}")

out = {"where": where}
cur.execute(
    """
    select p.proname
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public'
      and (
        p.proname ilike '%commission%'
        or p.proname ilike '%protection_fee%'
      )
    order by 1
    """
)
out["commission_fns"] = [r[0] for r in cur.fetchall()]

cur.execute(
    """
    select column_name from information_schema.columns
    where table_schema='public' and table_name='fleaber_commissions'
    order by 1
    """
)
try:
    out["fleaber_commissions_cols"] = [r[0] for r in cur.fetchall()]
except Exception as e:
    conn.rollback()
    out["fleaber_commissions_cols"] = f"err:{e}"

cur.execute(
    """
    select source, count(*)::int
    from public.fleaber_commissions
    group by 1 order by 2 desc
    limit 20
    """
)
try:
    out["commission_sources"] = {str(r[0]): r[1] for r in cur.fetchall()}
except Exception as e:
    conn.rollback()
    out["commission_sources"] = f"err:{e}"

# short fake QA pis
cur.execute(
    """
    select id::text, status::text, stripe_payment_intent_id, amount_paid_cents
    from public.orders
    where coalesce(stripe_payment_intent_id,'') <> ''
      and (
        length(stripe_payment_intent_id) < 20
        or stripe_payment_intent_id ~* 'qa|test|fake|dummy'
      )
    order by created_at desc nulls last
    limit 30
    """
)
out["fake_or_short_pis"] = [
    {"id": r[0], "status": r[1], "pi": r[2], "paid": r[3]} for r in cur.fetchall()
]

conn.close()
OUTJ.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
print(json.dumps(out, indent=2, default=str)[:4000])
