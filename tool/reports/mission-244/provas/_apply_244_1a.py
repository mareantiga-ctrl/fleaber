"""Mission 244.1 A: apply cancelado_reembolsado mig + reconcile already-pago queue."""
from __future__ import annotations

import importlib.util
import json
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
MIG = (
    ROOT
    / "supabase"
    / "migrations"
    / "20261112094410_c1_244_1_cancelado_paid_status_batata.sql"
)
OUT_DIR = ROOT / "tool" / "reports" / "mission-244" / "provas"

spec = importlib.util.spec_from_file_location(
    "pg", ROOT / "tool" / "reports" / "204-fecho" / "pg_credman.py"
)
pg = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pg)
conn, where = pg.connect()
cur = conn.cursor()

report: dict = {
    "mission": "244.1A",
    "connected": where,
    "ts_utc": datetime.now(timezone.utc).isoformat(),
    "live_enabled_touched": False,
    "before": {},
    "migration": {},
    "reconcile": {},
    "after": {},
    "ids": {},
}


def q(sql: str):
    cur.execute(sql)
    if not cur.description:
        return None
    cols = [d[0] for d in cur.description]
    rows = cur.fetchall()
    return {"cols": cols, "rows": [dict(zip(cols, r)) for r in rows]}


# --- BEFORE: open queue ---
before_queue = q(
    """
    select q.attempt_id::text, q.reason, q.enqueued_at::text, q.processed_at::text,
           a.status as attempt_status,
           a.stripe_checkout_session_id as a_cs,
           a.stripe_payment_intent_id as a_pi,
           o.id::text as order_id, o.status as order_status,
           o.amount_paid_cents, o.stripe_checkout_session_id as o_cs,
           o.stripe_payment_intent_id as o_pi,
           o.stripe_refund_id, o.stock_units_applied,
           h.status as hold_status
    from public.commerce_checkout_expire_queue q
    join public.commerce_checkout_attempts a on a.id = q.attempt_id
    left join lateral (
      select * from public.orders oo
      where oo.checkout_attempt_id = q.attempt_id
      order by oo.created_at desc nulls last limit 1
    ) o on true
    left join lateral (
      select * from public.commerce_checkout_holds hh
      where hh.attempt_id = q.attempt_id
      order by hh.created_at desc nulls last limit 1
    ) h on true
    where q.processed_at is null
    order by q.enqueued_at nulls first
    """
)
report["before"]["expire_queue_open"] = before_queue
report["ids"]["expire_queue_attempts"] = [
    r["attempt_id"] for r in (before_queue["rows"] if before_queue else [])
]
report["ids"]["expire_queue_orders"] = [
    r["order_id"]
    for r in (before_queue["rows"] if before_queue else [])
    if r.get("order_id")
]

before_c8 = q(
    """
    select o.id::text, o.status, o.amount_paid_cents,
           o.stripe_checkout_session_id, o.stripe_payment_intent_id,
           o.stripe_refund_id, o.stripe_refunded_at::text,
           o.stock_units_applied, o.expiry_reason,
           o.checkout_attempt_id::text, a.status as attempt_status,
           o.created_at::text
    from public.orders o
    left join public.commerce_checkout_attempts a on a.id = o.checkout_attempt_id
    where lower(trim(o.status)) = 'cancelado'
      and coalesce(o.amount_paid_cents, 0) > 0
      and o.created_at >= timezone('utc', now()) - interval '21 days'
    order by o.created_at desc
    limit 20
    """
)
report["before"]["cancelado_paid_samples"] = before_c8
report["ids"]["cancelado_paid_orders"] = [
    r["id"] for r in (before_c8["rows"] if before_c8 else [])
]

chk_before = q(
    """
    select pg_get_constraintdef(oid) as def
    from pg_constraint where conname = 'orders_status_batata_check'
    """
)
report["before"]["orders_status_check"] = chk_before

enabled = q(
    """
    select job_name, enabled from public.batata_edge_job_config
    where job_name = 'reconcile_stale_checkouts'
    """
)
report["before"]["edge_job"] = enabled

# --- APPLY MIGRATION ---
mig_entry = {"file": MIG.name, "ok": False, "error": None}
try:
    cur.execute(MIG.read_text(encoding="utf-8"))
    # autocommit True on connect — still fine
    mig_entry["ok"] = True
except Exception as e:
    mig_entry["error"] = str(e)
report["migration"] = mig_entry

# --- RUN already-pago GC (safe; no LIVE flip) ---
reconcile = {"ok": False, "error": None, "result": None}
if mig_entry["ok"]:
    try:
        cur.execute("select public.batata_expire_queue_gc_order_already_pago(50)")
        reconcile["result"] = cur.fetchone()[0]
        reconcile["ok"] = True
    except Exception as e:
        reconcile["error"] = str(e)
report["reconcile"] = reconcile

# --- AFTER ---
after_queue = q(
    """
    select count(*)::int as open_count
    from public.commerce_checkout_expire_queue where processed_at is null
    """
)
report["after"]["expire_queue_open_count"] = after_queue

attempt_ids = report["ids"]["expire_queue_attempts"]
if attempt_ids:
    cur.execute(
        """
        select q.attempt_id::text, q.reason, q.processed_at::text, q.stripe_status,
               q.result, a.status as attempt_status,
               a.stripe_payment_intent_id as a_pi,
               o.id::text as order_id, o.status as order_status,
               o.amount_paid_cents, o.stock_units_applied,
               h.status as hold_status
        from public.commerce_checkout_expire_queue q
        join public.commerce_checkout_attempts a on a.id = q.attempt_id
        left join lateral (
          select * from public.orders oo
          where oo.checkout_attempt_id = q.attempt_id
          order by oo.created_at desc nulls last limit 1
        ) o on true
        left join lateral (
          select * from public.commerce_checkout_holds hh
          where hh.attempt_id = q.attempt_id
          order by hh.created_at desc nulls last limit 1
        ) h on true
        where q.attempt_id = any (%s::uuid[])
        """,
        (attempt_ids,),
    )
    cols = [d[0] for d in cur.description]
    report["after"]["reconciled_queue_rows"] = [
        dict(zip(cols, r)) for r in cur.fetchall()
    ]
else:
    report["after"]["reconciled_queue_rows"] = []

c8_ids = report["ids"]["cancelado_paid_orders"]
if c8_ids:
    cur.execute(
        """
        select o.id::text, o.status, o.amount_paid_cents, o.stripe_refund_id,
               o.stripe_refunded_at::text, o.stock_units_applied,
               o.checkout_attempt_id::text
        from public.orders o
        where o.id = any (%s::uuid[])
        """,
        (c8_ids,),
    )
    cols = [d[0] for d in cur.description]
    report["after"]["healed_cancelado_paid"] = [
        dict(zip(cols, r)) for r in cur.fetchall()
    ]
else:
    report["after"]["healed_cancelado_paid"] = []

chk_after = q(
    """
    select pg_get_constraintdef(oid) as def
    from pg_constraint where conname = 'orders_status_batata_check'
    """
)
report["after"]["orders_status_check"] = chk_after

cur.execute(
    """
    select exists (
      select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
      where n.nspname='public' and p.proname='batata_expire_queue_gc_order_already_pago'
    )
    """
)
report["after"]["gc_already_pago_fn"] = cur.fetchone()[0]

cur.execute(
    """
    select pg_get_functiondef(p.oid)
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='batata_finalize_stripe_order_refund'
    order by p.oid desc limit 1
    """
)
fin_def = cur.fetchone()[0]
report["after"]["finalize_uses_cancelado_reembolsado"] = (
    "cancelado_reembolsado" in fin_def
)

enabled_after = q(
    """
    select job_name, enabled from public.batata_edge_job_config
    where job_name = 'reconcile_stale_checkouts'
    """
)
report["after"]["edge_job"] = enabled_after

# residual cancelado+paid
residual = q(
    """
    select count(*)::int as n
    from public.orders
    where lower(trim(status)) = 'cancelado'
      and coalesce(amount_paid_cents, 0) > 0
      and nullif(trim(coalesce(stripe_refund_id,'')),'') is not null
    """
)
report["after"]["residual_cancelado_paid_with_refund"] = residual

open_n = (
    after_queue["rows"][0]["open_count"]
    if after_queue and after_queue["rows"]
    else None
)
report["pass"] = bool(
    mig_entry["ok"]
    and reconcile.get("ok")
    and open_n == 0
    and report["after"]["finalize_uses_cancelado_reembolsado"]
    and "cancelado_reembolsado"
    in ((chk_after["rows"][0]["def"] if chk_after and chk_after["rows"] else "") or "")
    and (residual["rows"][0]["n"] if residual and residual["rows"] else 1) == 0
    and enabled_after
    and enabled_after["rows"]
    and enabled_after["rows"][0]["enabled"] is True  # unchanged; we did not flip
)

OUT_DIR.mkdir(parents=True, exist_ok=True)
out_main = OUT_DIR / "244_1a_expire_queue_and_cancelado_paid.json"
out_main.write_text(
    json.dumps(report, ensure_ascii=False, default=str, indent=2), encoding="utf-8"
)

# Slim prova files
(OUT_DIR / "244_1a_expire_queue_before.json").write_text(
    json.dumps(before_queue, ensure_ascii=False, default=str, indent=2), encoding="utf-8"
)
(OUT_DIR / "244_1a_expire_queue_after.json").write_text(
    json.dumps(
        {
            "open_count": open_n,
            "reconciled": report["after"].get("reconciled_queue_rows"),
            "gc_result": reconcile.get("result"),
        },
        ensure_ascii=False,
        default=str,
        indent=2,
    ),
    encoding="utf-8",
)
(OUT_DIR / "244_1a_cancelado_paid_heal.json").write_text(
    json.dumps(
        {
            "before": before_c8,
            "after": report["after"].get("healed_cancelado_paid"),
            "check_before": chk_before,
            "check_after": chk_after,
            "invariant": {
                "status_when_amount_paid_and_refund": "cancelado_reembolsado",
                "stock_flag": "stock_units_applied",
                "never_wipe_amount_paid": True,
            },
        },
        ensure_ascii=False,
        default=str,
        indent=2,
    ),
    encoding="utf-8",
)

print(json.dumps({"pass": report["pass"], "out": str(out_main), "open": open_n}, indent=2))
cur.close()
conn.close()
