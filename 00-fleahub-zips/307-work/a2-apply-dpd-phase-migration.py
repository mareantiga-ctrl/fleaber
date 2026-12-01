#!/usr/bin/env python3
"""A2-307: apply additive DPD phase + shipping notif migration to prod. No money rewrites."""
from __future__ import annotations

import subprocess
from pathlib import Path

import psycopg2

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
SQL = (
    ROOT
    / "supabase"
    / "migrations"
    / "20261201183000_c1_307_a2_dpd_phase_cycle_notif_batata.sql"
).read_text(encoding="utf-8")

PS = (ROOT / "tool/reports/mission-302/_dump_chat_guard.py").read_text(encoding="utf-8")
start = PS.index('PS = r"""') + len('PS = r"""')
end = PS.index('"""', start)
pw = subprocess.check_output(["powershell", "-NoProfile", "-Command", PS[start:end]], text=True).strip()

conn = psycopg2.connect(
    host="aws-1-eu-west-1.pooler.supabase.com",
    port=5432,
    dbname="postgres",
    user="postgres.bpmpkzwnrbmuqnhgdscf",
    password=pw,
    sslmode="require",
)
conn.autocommit = True
cur = conn.cursor()
cur.execute(SQL)
print("applied migration OK")

# verify columns + functions
cur.execute(
    """
    select column_name from information_schema.columns
    where table_schema='public' and table_name='orders'
      and column_name in ('dpd_phase','dpd_transit_at','dpd_pickup_at')
    order by 1
    """
)
print("cols", [r[0] for r in cur.fetchall()])
cur.execute(
    """
    select proname from pg_proc
    where proname in (
      'batata_orders_notify_dpd_phase',
      'batata_orders_notify_shipping_cycle',
      'batata_orders_stamp_dpd_labeled'
    )
    order by 1
    """
)
print("fns", [r[0] for r in cur.fetchall()])
cur.execute("select public.batata_chat_is_forged_inbox_preview('Em trânsito')")
print("forged Em trânsito", cur.fetchone()[0])
conn.close()
