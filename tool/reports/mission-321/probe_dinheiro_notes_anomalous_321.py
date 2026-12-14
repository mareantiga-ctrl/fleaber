#!/usr/bin/env python3
"""LM-01057 notes forgeable + LM-01218 anomalous finance statuses."""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\dinheiro_notes_anomalous_321.json"
)

conn, where = connect()
cur = conn.cursor()
out = {"where": where}

# notes column + RLS/triggers
cur.execute(
    """
    select column_name from information_schema.columns
    where table_schema='public' and table_name='orders'
      and column_name ilike '%note%'
    order by 1
    """
)
out["note_cols"] = [r[0] for r in cur.fetchall()]

cur.execute(
    """
    select tgname, pg_get_triggerdef(oid)
    from pg_trigger
    where tgrelid='public.orders'::regclass and not tgisinternal
      and (tgname ilike '%note%' or tgname ilike '%guard%' or tgname ilike '%money%'
           or tgname ilike '%status%' or tgname ilike '%stripe%')
    order by 1
    """
)
out["order_triggers_sample"] = [
    {"name": r[0], "def": (r[1] or "")[:200]} for r in cur.fetchall()
]

# anomalous statuses
cur.execute(
    """
    select status, count(*)::int
    from public.orders
    where created_at > now() - interval '90 days'
    group by 1 order by 2 desc
    """
)
out["status_hist_90d"] = {str(r[0]): r[1] for r in cur.fetchall()}

# pago + refund id without reembolsado
cur.execute(
    """
    select count(*)::int from public.orders
    where status::text ilike '%pago%'
      and coalesce(stripe_refund_id,'') <> ''
      and status::text not ilike '%reembols%'
    """
)
out["pago_with_refund_id"] = cur.fetchone()[0]

# cancelado + amount paid without refund
cur.execute(
    """
    select count(*)::int from public.orders
    where status::text = 'cancelado'
      and coalesce(amount_paid_cents,0) > 0
      and coalesce(stripe_refund_id,'') = ''
      and created_at > now() - interval '90 days'
    """
)
try:
    out["cancelado_with_paid_no_refund_90d"] = cur.fetchone()[0]
except Exception as e:
    conn.rollback()
    out["cancelado_with_paid_no_refund_90d"] = f"err:{e}"

# payment_processing attempts
cur.execute(
    """
    select status, count(*)::int
    from public.commerce_checkout_attempts
    where created_at > now() - interval '7 days'
    group by 1 order by 2 desc
    """
)
out["attempts_7d"] = {str(r[0]): r[1] for r in cur.fetchall()}

# policies on notes update for buyer
cur.execute(
    """
    select polname, polcmd,
           array(select rolname from pg_roles where oid = any(polroles)) as roles,
           pg_get_expr(polqual, polrelid) as using_expr,
           pg_get_expr(polwithcheck, polrelid) as check_expr
    from pg_policy
    where polrelid='public.orders'::regclass
    order by 1
    """
)
out["order_policies"] = [
    {
        "name": r[0],
        "cmd": r[1],
        "roles": list(r[2] or []),
        "using": r[3],
        "check": r[4],
    }
    for r in cur.fetchall()
]

conn.close()
OUT.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
print(json.dumps(out, indent=2, default=str)[:5000])
