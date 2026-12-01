#!/usr/bin/env python3
"""A2-307.1: full DPD QA ordered cycle on a TEST order.

Creates/uses a QA order path with ordered phases:
  labeled → accept → transit → pickup → entregue
Validates chat cards / notifications / dpd_phase at each step.
Never enables DPD comercial. Uses GUC + service_role claims like 303 QA sims.
"""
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


def now():
    return datetime.now(timezone.utc).isoformat()


PS = (ROOT / "tool/reports/mission-302/_dump_chat_guard.py").read_text(encoding="utf-8")
start = PS.index('PS = r"""') + len('PS = r"""')
end = PS.index('"""', start)
pw = subprocess.check_output(["powershell", "-NoProfile", "-Command", PS[start:end]], text=True).strip()


def connect(autocommit=True):
    c = psycopg2.connect(
        host="aws-1-eu-west-1.pooler.supabase.com",
        port=5432,
        dbname="postgres",
        user="postgres.bpmpkzwnrbmuqnhgdscf",
        password=pw,
        sslmode="require",
    )
    c.autocommit = autocommit
    return c


def service_guc(cur):
    cur.execute("select set_config('batata.allow_internal_order_cols','1',true)")
    cur.execute("select set_config('request.jwt.claim.role','service_role',true)")
    cur.execute(
        "select set_config('request.jwt.claims','{\"role\":\"service_role\"}',true)"
    )


report = {"at": now(), "mode": "qa", "commercial": "OFF", "steps": []}

conn = connect(True)
cur = conn.cursor(cursor_factory=psycopg2.extras.RealDictCursor)

# Prefer a pago/enviado DPD QA order; else seed from known QA guide pattern on a pago DPD order
cur.execute(
    """
    select id::text, status, dpd_phase, dpd_tracking_code, ops_dpd_mode,
           buyer_id::text, seller_id::text, product_id::text, price_total::float8
    from orders
    where ops_dpd_mode = 'qa'
      and coalesce(dpd_tracking_code,'') <> ''
      and status in ('pago','enviado')
      and lower(coalesce(shipping_method,'')) not like '%%hand%%'
      and lower(coalesce(shipping_method,'')) not like '%%m[aã]o%%'
    order by created_at desc
    limit 5
    """
)
candidates = [dict(r) for r in cur.fetchall()]
report["candidates"] = candidates

if not candidates:
    # Fall back: find any QA DPD pago without requiring existing guide — attach synthetic QA guide
    cur.execute(
        """
        select id::text, status, dpd_phase, dpd_tracking_code, ops_dpd_mode,
               buyer_id::text, seller_id::text, product_id::text, price_total::float8
        from orders
        where ops_dpd_mode = 'qa'
          and status = 'pago'
          and (
            lower(coalesce(shipping_method,'')) like '%%dpd%%'
            or lower(coalesce(shipping_method,'')) like '%%transport%%'
            or lower(coalesce(dpd_service,'')) like '%%shop%%'
            or delivery_point_ref is not null
          )
        order by created_at desc
        limit 5
        """
    )
    candidates = [dict(r) for r in cur.fetchall()]
    report["candidates_fallback"] = candidates

if not candidates:
    report["verdict"] = "BLOCKED_NO_QA_DPD_ORDER"
    (OUT / "A2_3071_DPD_QA_ORDERED_CYCLE.json").write_text(
        json.dumps(report, indent=2, default=str), encoding="utf-8"
    )
    print(json.dumps(report, indent=2, default=str))
    raise SystemExit(0)

order = candidates[0]
oid = order["id"]
report["order_id"] = oid
report["seed"] = order

# Ensure QA guide + labeled phase if missing (synthetic QA guide — not commercial create)
conn2 = connect(False)
cur2 = conn2.cursor(cursor_factory=psycopg2.extras.RealDictCursor)
service_guc(cur2)
if not order.get("dpd_tracking_code"):
    guide = f"QA3071{oid.replace('-','')[:10].upper()}"
    cur2.execute(
        """
        update orders
        set dpd_tracking_code = coalesce(nullif(dpd_tracking_code,''), %s),
            dpd_created_at = coalesce(dpd_created_at, now()),
            ops_dpd_mode = 'qa'
        where id = %s::uuid
        returning id::text, dpd_tracking_code, dpd_phase, status
        """,
        (guide, oid),
    )
    report["steps"].append({"step": "ensure_qa_guide", "row": dict(cur2.fetchone())})
conn2.commit()
conn2.close()

# Helper: snapshot phase + notifs + chat


def snapshot(label: str):
    c = connect(True)
    cu = c.cursor(cursor_factory=psycopg2.extras.RealDictCursor)
    cu.execute(
        """
        select status, dpd_phase, dpd_accept_at::text, dpd_transit_at::text,
               dpd_pickup_at::text, dpd_delivered_at::text, shipped_at::text
        from orders where id=%s::uuid
        """,
        (oid,),
    )
    o = dict(cu.fetchone())
    cu.execute(
        """
        select kind, title, dedupe_key, created_at::text
        from user_notifications
        where dedupe_key like %s
        order by created_at
        """,
        (f"%{oid}%",),
    )
    notifs = [dict(r) for r in cu.fetchall()]
    cu.execute(
        """
        select left(text,160) as text, created_at::text
        from chat_messages
        where text like %s
        order by created_at desc
        limit 12
        """,
        (f"%{oid}%",),
    )
    msgs = [dict(r) for r in cu.fetchall()]
    c.close()
    return {"label": label, "order": o, "notifs": notifs, "msgs": msgs}


report["steps"].append({"step": "baseline", **snapshot("baseline")})

# Ordered phase updates (status stays enviado until final entregue)
phases = [
    ("accept", {"dpd_phase": "accept"}, "pago_or_enviado"),
    ("transit", {"dpd_phase": "transit"}, "enviado"),
    ("pickup", {"dpd_phase": "pickup"}, "enviado"),
]

for name, patch, _expect in phases:
    c = connect(False)
    cu = c.cursor(cursor_factory=psycopg2.extras.RealDictCursor)
    service_guc(cu)
    # First accept may also need status→enviado if still pago
    if name == "accept":
        cu.execute(
            """
            update orders
            set
              dpd_phase = 'accept',
              dpd_accept_at = coalesce(dpd_accept_at, now()),
              status = case when status = 'pago' then 'enviado' else status end,
              shipped_at = coalesce(shipped_at, now())
            where id = %s::uuid
            returning id::text, status, dpd_phase
            """,
            (oid,),
        )
    elif name == "transit":
        cu.execute(
            """
            update orders
            set dpd_phase = 'transit',
                dpd_transit_at = coalesce(dpd_transit_at, now()),
                dpd_accept_at = coalesce(dpd_accept_at, now())
            where id = %s::uuid and status = 'enviado'
            returning id::text, status, dpd_phase
            """,
            (oid,),
        )
    else:
        cu.execute(
            """
            update orders
            set dpd_phase = 'pickup',
                dpd_pickup_at = coalesce(dpd_pickup_at, now()),
                dpd_transit_at = coalesce(dpd_transit_at, now())
            where id = %s::uuid and status = 'enviado'
            returning id::text, status, dpd_phase
            """,
            (oid,),
        )
    row = cu.fetchone()
    c.commit()
    c.close()
    snap = snapshot(name)
    report["steps"].append({"step": name, "update": dict(row) if row else None, **snap})

# Final entregue
c = connect(False)
cu = c.cursor(cursor_factory=psycopg2.extras.RealDictCursor)
service_guc(cu)
cu.execute(
    """
    update orders
    set status = 'entregue',
        dpd_phase = 'delivered',
        dpd_delivered_at = coalesce(dpd_delivered_at, now())
    where id = %s::uuid and status = 'enviado'
    returning id::text, status, dpd_phase
    """,
    (oid,),
)
row = cu.fetchone()
c.commit()
c.close()
snap = snapshot("entregue")
report["steps"].append({"step": "entregue", "update": dict(row) if row else None, **snap})

# Evaluate
final = snap["order"]
phase_notifs = [
    n
    for n in snap["notifs"]
    if n.get("kind") in ("dpd_accepted", "dpd_in_transit", "dpd_at_pickup", "reservation_order_shipped", "reservation_order_completed")
]
report["phase_notif_kinds"] = sorted({n["kind"] for n in phase_notifs})
report["final_status"] = final.get("status")
report["final_phase"] = final.get("dpd_phase")
report["verdict"] = (
    "PASS_ORDERED_CYCLE"
    if final.get("status") == "entregue" and final.get("dpd_phase") == "delivered"
    and {"dpd_accepted", "dpd_in_transit", "dpd_at_pickup"}.issubset(set(report["phase_notif_kinds"]))
    else "PARTIAL_OR_FAIL"
)

(OUT / "A2_3071_DPD_QA_ORDERED_CYCLE.json").write_text(
    json.dumps(report, indent=2, default=str), encoding="utf-8"
)
print(
    json.dumps(
        {
            "order_id": oid,
            "verdict": report["verdict"],
            "final_status": report["final_status"],
            "final_phase": report["final_phase"],
            "phase_notif_kinds": report["phase_notif_kinds"],
            "steps": [s["step"] for s in report["steps"]],
        },
        indent=2,
        default=str,
    )
)
