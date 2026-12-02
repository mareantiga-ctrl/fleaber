#!/usr/bin/env python3
"""A2-307: dry-run batata_seller_mark_hand_enviado with full rollback."""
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

oid = "4182f2f4-b5c9-44b2-b1fb-70cf1c4023a4"
report: dict = {"order_id": oid, "reads_then_rollback": True}

cur.execute(
    "select id::text, status, seller_id::text, buyer_id::text, shipping_method, shipped_at::text "
    "from orders where id=%s",
    (oid,),
)
before = dict(cur.fetchone())
report["before"] = before
seller = before["seller_id"]

cur.execute("select set_config('request.jwt.claim.sub', %s, true)", (seller,))
cur.execute("select set_config('request.jwt.claim.role', 'authenticated', true)")
cur.execute("set local role authenticated")
try:
    cur.execute("select public.batata_seller_mark_hand_enviado(%s::uuid) as r", (oid,))
    report["rpc"] = cur.fetchone()["r"]
    cur.execute(
        "select status, shipped_at::text from orders where id=%s",
        (oid,),
    )
    report["after_in_txn"] = dict(cur.fetchone())
except Exception as e:
    report["rpc_error"] = str(e)

conn.rollback()

cur2 = conn.cursor(cursor_factory=psycopg2.extras.RealDictCursor)
cur2.execute(
    "select status, shipped_at::text from orders where id=%s",
    (oid,),
)
report["after_rollback"] = dict(cur2.fetchone())

cur2.execute(
    """
    select kind, count(*)::int as n
    from user_notifications
    where kind in (
      'reservation_order_shipped','order_paid_buyer','order_paid_seller',
      'seguro_fleaber_paid','reservation_order_completed','order_delivered',
      'dpd_in_transit','dpd_at_pickup','dpd_accepted'
    )
    group by 1
    order by 2 desc
    """
)
report["notif_kinds"] = [dict(r) for r in cur2.fetchall()]

cur2.execute(
    """
    select id::text, price_total::float8, amount_paid_cents, created_at::text,
           shipping_method, payment_method
    from orders
    where status='pago' and (
      lower(coalesce(shipping_method,'')) in ('hand','mão','mao')
      or lower(coalesce(shipping_method,'')) like '%%hand%%'
      or lower(coalesce(shipping_method,'')) like '%%m[aã]o%%'
      or lower(coalesce(shipping_method,'')) like '%%entrega em m%%'
    )
    order by created_at
    """
)
rows = [dict(r) for r in cur2.fetchall()]
(OUT / "A2_307_HAND_PAGO_LIST.json").write_text(
    json.dumps({"count": len(rows), "orders": rows}, indent=2, default=str),
    encoding="utf-8",
)
report["hand_pago_count"] = len(rows)

(OUT / "A2_307_HAND_RPC_ROLLBACK.json").write_text(
    json.dumps(report, indent=2, default=str), encoding="utf-8"
)
print(json.dumps(report, indent=2, default=str))
conn.close()
