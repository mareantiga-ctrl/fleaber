#!/usr/bin/env python3
"""A2 Mission 307 — read-only probe: hand stuck in pago + money mismatches.
No updates. Uses CredMan dump pattern from mission-302/304.
"""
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
ps = PS[start:end]
pw = subprocess.check_output(["powershell", "-NoProfile", "-Command", ps], text=True).strip()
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

report: dict = {"mission": "307", "agent": "A2", "reads_only": True}

# 1) Hand chat preview allowlist (304 claim)
for t in ("Encomenda enviada", "Encomenda concluída", "encomenda"):
    cur.execute("select public.batata_chat_is_forged_inbox_preview(%s) as forged", (t,))
    forged = cur.fetchone()["forged"]
    cur.execute("select public.batata_chat_client_notes_allowed(%s) as allowed", (t,))
    allowed = cur.fetchone()["allowed"]
    report.setdefault("preview_guard", {})[t] = {"forged": forged, "allowed": allowed}

# 2) Hand / mão stuck in pago
cur.execute(
    """
    select id::text, status, shipping_method, payment_method,
           price_total::float8 as price_total,
           amount_paid_cents,
           stock_units_applied,
           shipped_at, completed_at,
           ops_stripe_mode, ops_dpd_mode,
           created_at::text
    from public.orders
    where status = 'pago'
      and (
        lower(coalesce(shipping_method,'')) in ('hand','mão','mao')
        or lower(coalesce(shipping_method,'')) like '%%m[aã]o%%'
        or lower(coalesce(shipping_method,'')) like '%%hand%%'
        or lower(coalesce(shipping_method,'')) like '%%entrega em m%%'
      )
    order by created_at desc
    limit 100
    """
)
hand_pago = [dict(r) for r in cur.fetchall()]
report["hand_pago_count"] = len(hand_pago)
report["hand_pago_sample"] = hand_pago[:25]

# 3) Money inconsistency: paid with amount_paid_cents vs price_total*100
cur.execute(
    """
    select id::text, status, shipping_method,
           price_total::float8 as price_total,
           amount_paid_cents,
           round(price_total::numeric * 100)::int as expected_cents,
           (amount_paid_cents - round(price_total::numeric * 100)::int) as delta_cents,
           stock_units_applied,
           stripe_payment_intent_id is not null as has_pi,
           ops_stripe_mode,
           created_at::text
    from public.orders
    where status in ('pago','enviado','entregue','concluido')
      and amount_paid_cents is not null
      and price_total is not null
      and amount_paid_cents <> round(price_total::numeric * 100)::int
    order by abs(amount_paid_cents - round(price_total::numeric * 100)::int) desc
    limit 50
    """
)
money_mismatch = [dict(r) for r in cur.fetchall()]
report["money_mismatch_paid_count"] = len(money_mismatch)
report["money_mismatch_sample"] = money_mismatch[:30]

# 4) DPD phase columns presence
cur.execute(
    """
    select column_name
    from information_schema.columns
    where table_schema='public' and table_name='orders'
      and column_name like 'dpd%%'
    order by column_name
    """
)
report["orders_dpd_columns"] = [r["column_name"] for r in cur.fetchall()]

# 5) Reservation policy: soft-hold absence + 45min in function source
cur.execute(
    """
    select pg_get_functiondef(p.oid) as def
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname='public' and p.proname='batata_reserve_with_policy'
    limit 1
    """
)
row = cur.fetchone()
src = (row or {}).get("def") or ""
report["reserve_policy"] = {
    "has_soft_hold_string": "soft_hold" in src.lower() or "softhold" in src.lower(),
    "has_45_minutes": "45 minutes" in src.lower() or "interval '45" in src.lower(),
    "mentions_pending_block": "pending" in src.lower() and "bloque" in src.lower(),
    "def_len": len(src),
}

# 6) Recent DPD cycle orders from 303
cur.execute(
    """
    select id::text, status, price_total::float8, dpd_tracking_code,
           dpd_accept_at::text, dpd_delivered_at::text, dpd_created_at::text,
           shipped_at::text, ops_dpd_mode
    from public.orders
    where id::text like '9ef9e09c%%' or id::text like '83f36d59%%'
       or id::text like '4182f2f4%%'
    """
)
report["known_cycle_orders"] = [dict(r) for r in cur.fetchall()]

# 7) Active lives hygiene
cur.execute(
    """
    select count(*)::int as active_lives
    from public.lives
    where coalesce(is_active,false)=true or lower(coalesce(status,''))='live'
    """
)
report["active_lives"] = cur.fetchone()["active_lives"]

out_path = OUT / "A2_307_BASELINE_PROBE.json"
out_path.write_text(json.dumps(report, indent=2, default=str), encoding="utf-8")
print(json.dumps({k: report[k] for k in report if k not in ("hand_pago_sample", "money_mismatch_sample", "reserve_policy")}, indent=2, default=str))
print("wrote", out_path)
print("hand_pago", report["hand_pago_count"], "money_mismatch", report["money_mismatch_paid_count"])
print("preview", report["preview_guard"])
print("reserve soft_hold", report["reserve_policy"]["has_soft_hold_string"], "45min", report["reserve_policy"]["has_45_minutes"])
conn.close()
