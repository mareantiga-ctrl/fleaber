#!/usr/bin/env python3
"""A4-307.1 SQL probes for omitted findings. No secrets written."""
from __future__ import annotations

import json
import subprocess
from datetime import datetime, timezone
from pathlib import Path

import psycopg2

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
PS = (ROOT / "tool/reports/mission-302/_dump_chat_guard.py").read_text(encoding="utf-8")
start = PS.index('PS = r"""') + len('PS = r"""')
end = PS.index('"""', start)
pw = subprocess.check_output(
    ["powershell", "-NoProfile", "-Command", PS[start:end]], text=True
).strip()

conn = psycopg2.connect(
    host="aws-1-eu-west-1.pooler.supabase.com",
    port=5432,
    dbname="postgres",
    user="postgres.bpmpkzwnrbmuqnhgdscf",
    password=pw,
    sslmode="require",
)
cur = conn.cursor()
out: dict = {"at": datetime.now(timezone.utc).isoformat(), "probes": {}}


def q(sql, args=None):
    cur.execute(sql, args or ())
    return cur.fetchall()


cur.execute(
    """
    select column_name from information_schema.columns
    where table_schema='public' and table_name='live_items' order by ordinal_position
    """
)
cols = [r[0] for r in cur.fetchall()]
out["probes"]["live_items_columns"] = cols
out["probes"]["live_items_qtyish"] = [
    c for c in cols if any(x in c for x in ("qty", "stock", "available", "broadcast"))
]

try:
    out["probes"]["stripe_dispute_evidence_uploads_grants"] = [
        list(r)
        for r in q(
            """
            select grantee, privilege_type from information_schema.role_table_grants
            where table_schema='public' and table_name='stripe_dispute_evidence_uploads'
            order by 1,2
            """
        )
    ]
except Exception as e:
    conn.rollback()
    out["probes"]["stripe_dispute_evidence_uploads_grants"] = str(e)[:240]

out["probes"]["dispute_tables"] = list(
    q(
        """
        select to_regclass('public.stripe_dispute_evidence_uploads')::text,
               to_regclass('public.stripe_disputes')::text
        """
    )[0]
)

out["probes"]["dpd_phase_cols"] = [
    r[0]
    for r in q(
        """
        select column_name from information_schema.columns
        where table_schema='public' and table_name='orders'
          and column_name in ('dpd_phase','dpd_transit_at','dpd_pickup_at')
        order by 1
        """
    )
]

qcol = next((c for c in ("available_qty", "quantity", "qty", "stock_qty") if c in cols), None)
bcol = next((c for c in ("is_broadcasting", "broadcasting", "is_broadcast") if c in cols), None)
if qcol:
    out["probes"]["live_items_pos_qty"] = q(
        f"select count(*) from live_items where coalesce({qcol},0)>0"
    )[0][0]
if bcol:
    out["probes"]["live_items_broadcasting"] = q(
        f"select count(*) from live_items where coalesce({bcol},false)=true"
    )[0][0]

ids = [r[0] for r in q("select id from live_items order by updated_at desc nulls last limit 5")]
samples = []
for i in ids:
    try:
        cur.execute("select public.batata_live_item_stock(%s::uuid)", (str(i),))
        samples.append({"id": str(i), "rpc": cur.fetchone()})
    except Exception as e:
        conn.rollback()
        samples.append({"id": str(i), "error": str(e)[:240]})
out["probes"]["stock_rpc_samples"] = samples

out["probes"]["hand_pago_count"] = q(
    """
    select count(*) from orders
    where status='pago' and (
      lower(coalesce(shipping_method,'')) like '%mao%'
      or lower(coalesce(shipping_method,'')) like '%mão%'
      or lower(coalesce(shipping_method,'')) like '%hand%'
    )
    """
)[0][0]

# orders columns for money
ocur = [
    r[0]
    for r in q(
        """
        select column_name from information_schema.columns
        where table_schema='public' and table_name='orders'
          and column_name in ('amount_paid_cents','price_total','total_cents','payment_intent_id')
        order by 1
        """
    )
]
out["probes"]["orders_money_cols"] = ocur
if "amount_paid_cents" in ocur:
    out["probes"]["paid_status_zero_amount_paid"] = q(
        """
        select count(*) from orders
        where status in ('pago','enviado','entregue','concluido')
          and coalesce(amount_paid_cents,0)=0
        """
    )[0][0]

out["probes"]["cancel_notif_fns"] = [
    r[0]
    for r in q(
        """
        select proname from pg_proc
        where proname::text ilike '%cancel%' and proname::text ilike '%notif%'
        order by 1
        """
    )
]
out["probes"]["dispute_fns"] = [
    r[0]
    for r in q(
        """
        select proname from pg_proc where proname::text ilike '%dispute%'
        order by 1 limit 40
        """
    )
]
out["probes"]["live_msg_relations"] = [
    r[0]
    for r in q(
        """
        select table_name from information_schema.views
        where table_schema='public' and (
          table_name::text ilike '%live%msg%' or table_name::text ilike '%purchase%broadcast%'
        )
        union
        select table_name from information_schema.tables
        where table_schema='public' and (
          table_name::text ilike '%live%msg%' or table_name::text ilike '%purchase%broadcast%'
        )
        order by 1
        """
    )
]

# legacy timestamps sample (RT-A4-2954-005)
out["probes"]["legacy_timestamp_gaps"] = {
    "entregue_no_shipped_at": q(
        """
        select count(*) from orders
        where status='entregue' and shipped_at is null
        """
    )[0][0]
    if "shipped_at"
    in [
        r[0]
        for r in q(
            "select column_name from information_schema.columns where table_schema='public' and table_name='orders' and column_name='shipped_at'"
        )
    ]
    else "no_shipped_at_col",
}

path = ROOT / "00-fleahub-zips/307.1-work/provas/A4_3071_SQL_OMITTED_PROBE.json"
path.write_text(json.dumps(out, ensure_ascii=False, indent=2, default=str), encoding="utf-8")
print(json.dumps(out["probes"], ensure_ascii=False, indent=2, default=str)[:4000])
conn.close()
