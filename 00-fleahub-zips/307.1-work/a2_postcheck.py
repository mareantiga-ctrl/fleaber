#!/usr/bin/env python3
"""A2-307.1 postchecks: hand backlog, cycle avaliação card, active lives."""
from __future__ import annotations

import json
import subprocess
from pathlib import Path

import psycopg2
import psycopg2.extras

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = ROOT / "00-fleahub-zips" / "307.1-work" / "a2-provas"
CYCLE = json.loads((OUT / "A2_3071_DPD_QA_ORDERED_CYCLE.json").read_text(encoding="utf-8"))
oid = CYCLE["order_id"]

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
cur = conn.cursor(cursor_factory=psycopg2.extras.RealDictCursor)

cur.execute(
    """
    select count(*)::int as n from orders
    where status='pago' and (
      lower(coalesce(shipping_method,'')) in ('hand','mão','mao')
      or lower(coalesce(shipping_method,'')) like '%%hand%%'
      or lower(coalesce(shipping_method,'')) like '%%m[aã]o%%'
      or lower(coalesce(shipping_method,'')) like '%%entrega em m%%'
    )
    """
)
hand_left = cur.fetchone()["n"]

cur.execute(
    """
    select status, dpd_phase, completed_at::text
    from orders where id=%s::uuid
    """,
    (oid,),
)
order = dict(cur.fetchone())

cur.execute(
    """
    select left(text,200) as text, created_at::text
    from chat_messages
    where text like %s and text like '%%reservation_order_completed%%'
    order by created_at desc limit 3
    """,
    (f"%{oid}%",),
)
completed_cards = [dict(r) for r in cur.fetchall()]

cur.execute(
    """
    select kind, title from user_notifications
    where dedupe_key like %s
      and kind in ('reservation_order_completed','dpd_accepted','dpd_in_transit','dpd_at_pickup','reservation_order_shipped')
    order by created_at
    """,
    (f"%{oid}%",),
)
notifs = [dict(r) for r in cur.fetchall()]

cur.execute(
    """
    select count(*)::int as n from lives
    where coalesce(is_active,false)=true or lower(coalesce(status,''))='live'
    """
)
lives = cur.fetchone()["n"]

# Avaliar CTA is app-side; BD proof = completed card + entregue + buyer notif
rep = {
    "hand_pago_remaining": hand_left,
    "cycle_order": order,
    "completed_chat_cards": completed_cards,
    "cycle_notifs": notifs,
    "avaliacao_ready_bd": order.get("status") == "entregue" and len(completed_cards) > 0,
    "active_lives": lives,
}
(OUT / "A2_3071_POSTCHECK.json").write_text(json.dumps(rep, indent=2, default=str), encoding="utf-8")
print(json.dumps(rep, indent=2, default=str))
conn.close()
