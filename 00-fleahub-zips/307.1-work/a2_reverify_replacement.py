#!/usr/bin/env python3
"""A2-307.1 replacement session: re-verify PROD without wiping historical provas."""
from __future__ import annotations

import json
import subprocess
from datetime import datetime, timezone
from pathlib import Path

import psycopg2
import psycopg2.extras

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = ROOT / "00-fleahub-zips" / "307.1-work" / "a2-provas"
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
conn.autocommit = True
cur = conn.cursor(cursor_factory=psycopg2.extras.RealDictCursor)

fix = json.loads((OUT / "A2_3071_HAND_PAGO_FIX_RESULTS.json").read_text(encoding="utf-8"))
ids = [r["id"] for r in fix["results"]]

cur.execute(
    """
    select id::text, status, shipped_at::text, amount_paid_cents, price_total::float8
    from orders where id = any(%s::uuid[])
    order by created_at
    """,
    (ids,),
)
rows = [dict(r) for r in cur.fetchall()]
enviado = sum(1 for r in rows if r["status"] == "enviado")
pago = sum(1 for r in rows if r["status"] == "pago")
other = [r for r in rows if r["status"] not in ("enviado", "pago")]

cur.execute(
    """
    select column_name, data_type
    from information_schema.columns
    where table_schema='public' and table_name='orders'
      and column_name in ('dpd_phase','dpd_transit_at','dpd_pickup_at')
    order by 1
    """
)
cols = [dict(r) for r in cur.fetchall()]

cur.execute(
    """
    select t.tgname, p.proname, t.tgenabled
    from pg_trigger t
    join pg_proc p on p.oid = t.tgfoid
    join pg_class c on c.oid = t.tgrelid
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname='public' and c.relname='orders'
      and p.proname in (
        'batata_orders_notify_dpd_phase',
        'batata_orders_notify_shipping_cycle',
        'batata_orders_stamp_dpd_labeled'
      )
    order by 1
    """
)
trigs = [dict(r) for r in cur.fetchall()]

cur.execute(
    "select public.batata_chat_is_forged_inbox_preview(%s) as forged",
    ("Em trânsito",),
)
forged = cur.fetchone()["forged"]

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

cycle_ids = [
    "99ddab35-d21a-4173-aa9a-1e91215ddf7d",  # prior session
    "44bed8e6-5a33-4149-a6eb-719b349cbcdb",  # replacement session
]
cycles = {}
for oid in cycle_ids:
    cur.execute(
        """
        select status, dpd_phase, shipped_at::text, completed_at::text
        from orders where id=%s::uuid
        """,
        (oid,),
    )
    cycle = dict(cur.fetchone())
    cur.execute(
        """
        select kind, title, created_at::text
        from user_notifications
        where dedupe_key like %s
          and kind in (
            'reservation_order_shipped','dpd_accepted','dpd_in_transit',
            'dpd_at_pickup','reservation_order_completed'
          )
        order by created_at
        """,
        (f"%{oid}%",),
    )
    notifs = [dict(r) for r in cur.fetchall()]
    cur.execute(
        """
        select left(text,180) as text, created_at::text
        from chat_messages
        where text like %s and (
          text like '%%reservation_order_shipped%%'
          or text like '%%reservation_order_completed%%'
        )
        order by created_at
        """,
        (f"%{oid}%",),
    )
    msgs = [dict(r) for r in cur.fetchall()]
    cycles[oid] = {"order": cycle, "notifs": notifs, "msgs": msgs}

# Prefer replacement cycle as primary post-check surface
oid = cycle_ids[1]
cycle = cycles[oid]["order"]
notifs = cycles[oid]["notifs"]
msgs = cycles[oid]["msgs"]

cur.execute(
    """
    select id::text, status, dpd_phase, ops_dpd_mode
    from orders
    where ops_dpd_mode='qa'
      and status in ('pago','enviado')
      and coalesce(dpd_tracking_code,'') <> ''
      and lower(coalesce(shipping_method,'')) not like '%%hand%%'
    order by created_at desc
    limit 5
    """
)
qa_cands = [dict(r) for r in cur.fetchall()]

cur.execute(
    """
    select count(*)::int as n from lives
    where coalesce(is_active,false)=true or lower(coalesce(status,''))='live'
    """
)
lives = cur.fetchone()["n"]

rep = {
    "at": datetime.now(timezone.utc).isoformat(),
    "session": "A2-replacement bc-8093a4cc",
    "sql_access": {
        "channel": "CredMan FleaberProdPostgres + psycopg2 pooler",
        "project": "bpmpkzwnrbmuqnhgdscf",
        "mcp_sql": "unavailable — not required",
    },
    "dpd_columns": cols,
    "dpd_triggers": trigs,
    "preview_em_transito_forged": forged,
    "hand_pago_remaining": hand_left,
    "fixed_19_spotcheck": {
        "ids": len(ids),
        "found": len(rows),
        "enviado": enviado,
        "pago": pago,
        "other": other,
        "sample": rows[:3],
    },
    "cycle_order": cycle,
    "cycle_notifs": notifs,
    "cycle_msgs": msgs,
    "cycles_both": cycles,
    "qa_candidates_remaining": qa_cands,
    "active_lives": lives,
    "verdict": {
        "dpd_mig_ok": len(cols) == 3 and len(trigs) == 3 and forged is False,
        "hand_pago_cleared": hand_left == 0 and enviado == 19 and pago == 0,
        "dpd_cycle_persisted": all(
            c["order"].get("status") == "entregue"
            and c["order"].get("dpd_phase") == "delivered"
            and len(c["notifs"]) >= 5
            for c in cycles.values()
        ),
    },
}

(OUT / "A2_3071_REVERIFY_REPLACEMENT.json").write_text(
    json.dumps(rep, indent=2, default=str), encoding="utf-8"
)
print(json.dumps({"verdict": rep["verdict"], "hand_left": hand_left, "enviado": enviado, "qa_cands": len(qa_cands), "lives": lives}, indent=2))
conn.close()
