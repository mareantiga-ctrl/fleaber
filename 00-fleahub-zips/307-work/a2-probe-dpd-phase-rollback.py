#!/usr/bin/env python3
"""A2-307: simulate ordered DPD phases on a disposable txn (rollback)."""
from __future__ import annotations

import json
import subprocess
from pathlib import Path

import psycopg2
import psycopg2.extras

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = ROOT / "00-fleahub-zips" / "307-work" / "a2-provas"
OUT.mkdir(parents=True, exist_ok=True)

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
conn.autocommit = False
cur = conn.cursor(cursor_factory=psycopg2.extras.RealDictCursor)

# Prefer an order already enviado with DPD guide if any; else use 9ef9e09c snapshot path in txn only
cur.execute(
    """
    select id::text, status, dpd_phase, dpd_tracking_code, buyer_id::text
    from orders
    where status = 'enviado'
      and coalesce(dpd_tracking_code,'') <> ''
    order by created_at desc
    limit 1
    """
)
row = cur.fetchone()
if not row:
    cur.execute(
        """
        select id::text, status, dpd_phase, dpd_tracking_code, buyer_id::text
        from orders where id = '9ef9e09c-5a18-4e06-a84d-a2e0eb54a580'
        """
    )
    row = cur.fetchone()

report = {"seed": dict(row), "steps": []}
oid = row["id"]

for phase in ("accept", "transit", "pickup"):
    cur.execute(
        "update orders set dpd_phase=%s where id=%s::uuid returning dpd_phase, status",
        (phase, oid),
    )
    after = dict(cur.fetchone())
    cur.execute(
        """
        select kind, title, dedupe_key
        from user_notifications
        where dedupe_key = %s
        """,
        (f"dpd_phase:{oid}:{phase}",),
    )
    notifs = [dict(r) for r in cur.fetchall()]
    report["steps"].append({"phase": phase, "order": after, "notifs": notifs})

conn.rollback()
(OUT / "A2_307_DPD_PHASE_ORDERED_ROLLBACK.json").write_text(
    json.dumps(report, indent=2, default=str), encoding="utf-8"
)
print(json.dumps(report, indent=2, default=str))
conn.close()
