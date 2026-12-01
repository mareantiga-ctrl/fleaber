#!/usr/bin/env python3
"""A2-307.1: verify DPD mig on PROD + deep investigate each hand pago."""
from __future__ import annotations

import json
import subprocess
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

report: dict = {
    "mission": "307.1",
    "agent": "A2",
    "sql_access": {
        "channel": "CredMan FleaberProdPostgres + psycopg2 pooler",
        "helper": "tool/reports/mission-302/_dump_chat_guard.py",
        "mcp_sql": "unavailable (mcp_auth only) — not required",
        "project": "bpmpkzwnrbmuqnhgdscf",
    },
}

# --- DPD mig verify ---
cur.execute(
    """
    select column_name, data_type
    from information_schema.columns
    where table_schema='public' and table_name='orders'
      and column_name in ('dpd_phase','dpd_transit_at','dpd_pickup_at')
    order by 1
    """
)
report["dpd_columns"] = [dict(r) for r in cur.fetchall()]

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
report["dpd_triggers"] = [dict(r) for r in cur.fetchall()]

cur.execute(
    "select public.batata_chat_is_forged_inbox_preview(%s) as forged",
    ("Em trânsito",),
)
report["preview_em_transito_forged"] = cur.fetchone()["forged"]

# --- Hand pago deep dive ---
cur.execute(
    """
    select
      o.id::text,
      o.status,
      o.shipping_method,
      o.payment_method,
      o.price_total::float8,
      o.amount_paid_cents,
      o.stock_units_applied,
      o.shipped_at::text,
      o.completed_at::text,
      o.created_at::text,
      o.ops_stripe_mode,
      o.ops_dpd_mode,
      o.stripe_payment_intent_id is not null as has_pi,
      o.stripe_refund_id is not null as has_refund,
      o.buyer_id::text,
      o.seller_id::text,
      o.product_id::text,
      p.is_sold as product_is_sold,
      coalesce(p.quantity,0)::int as product_qty,
      left(coalesce(p.title,''), 80) as product_title,
      (
        select count(*)::int from chat_messages cm
        where cm.text like '%%' || o.id::text || '%%'
          and cm.text like '%%reservation_order_shipped%%'
      ) as chat_shipped_cards,
      (
        select count(*)::int from chat_messages cm
        where cm.text like '%%' || o.id::text || '%%'
          and cm.text like '%%reservation_order_completed%%'
      ) as chat_completed_cards,
      (
        select count(*)::int from chat_messages cm
        where cm.text like '%%' || o.id::text || '%%'
          and (
            cm.text like '%%seguro_fleaber_paid%%'
            or cm.text like '%%order_paid%%'
            or cm.text like '%%Comprado%%'
          )
      ) as chat_paid_cards
    from orders o
    left join products p on p.id = o.product_id
    where o.status = 'pago'
      and (
        lower(coalesce(o.shipping_method,'')) in ('hand','mão','mao')
        or lower(coalesce(o.shipping_method,'')) like '%%hand%%'
        or lower(coalesce(o.shipping_method,'')) like '%%m[aã]o%%'
        or lower(coalesce(o.shipping_method,'')) like '%%entrega em m%%'
      )
    order by o.created_at
    """
)
hands = [dict(r) for r in cur.fetchall()]
report["hand_pago_count"] = len(hands)

classifications = []
for h in hands:
    cents_ok = (
        h["amount_paid_cents"] is not None
        and h["price_total"] is not None
        and int(h["amount_paid_cents"]) == int(round(float(h["price_total"]) * 100))
    )
    # Safe to mark enviado via seller RPC path if:
    # - paid consistently
    # - no refund
    # - still pago (stuck by old chat preview bug)
    # - product exists
    # - no completed card already (would be weird)
    safe = (
        cents_ok
        and not h["has_refund"]
        and h["status"] == "pago"
        and h["shipped_at"] is None
        and h["product_id"] is not None
        and (h["chat_completed_cards"] or 0) == 0
    )
    # Prefer service/seller RPC mark, not raw status force
    action = "MARK_ENVIADO_VIA_RPC" if safe else "LEAVE_NEEDS_HUMAN"
    reason = []
    if not cents_ok:
        reason.append("money_mismatch")
        action = "LEAVE_NEEDS_HUMAN"
    if h["has_refund"]:
        reason.append("has_refund")
        action = "LEAVE_NEEDS_HUMAN"
    if h["shipped_at"] is not None:
        reason.append("already_shipped_at")
    if (h["chat_shipped_cards"] or 0) > 0 and h["status"] == "pago":
        reason.append("chat_says_shipped_status_pago")
        action = "MARK_ENVIADO_VIA_RPC"  # reconcile UI/BD
        safe = True
    if (h["chat_completed_cards"] or 0) > 0:
        reason.append("already_completed_card")
        action = "LEAVE_NEEDS_HUMAN"
        safe = False
    if h["product_id"] is None:
        reason.append("missing_product")
        action = "LEAVE_NEEDS_HUMAN"
        safe = False
    if not reason:
        reason.append("stuck_pago_after_hand_chat_bug_likely")

    classifications.append(
        {
            "id": h["id"],
            "price_total": h["price_total"],
            "amount_paid_cents": h["amount_paid_cents"],
            "cents_ok": cents_ok,
            "product_title": h["product_title"],
            "product_is_sold": h["product_is_sold"],
            "chat_shipped_cards": h["chat_shipped_cards"],
            "chat_completed_cards": h["chat_completed_cards"],
            "chat_paid_cards": h["chat_paid_cards"],
            "created_at": h["created_at"],
            "seller_id": h["seller_id"],
            "buyer_id": h["buyer_id"],
            "safe": safe,
            "action": action,
            "reason": reason,
            "raw": h,
        }
    )

report["classifications"] = classifications
report["safe_mark_count"] = sum(1 for c in classifications if c["action"] == "MARK_ENVIADO_VIA_RPC")
report["leave_count"] = sum(1 for c in classifications if c["action"] == "LEAVE_NEEDS_HUMAN")

# Always refresh mig verify (idempotent).
(OUT / "A2_3071_DPD_MIG_VERIFY.json").write_text(
    json.dumps(
        {
            k: report[k]
            for k in (
                "sql_access",
                "dpd_columns",
                "dpd_triggers",
                "preview_em_transito_forged",
            )
        },
        indent=2,
        default=str,
    ),
    encoding="utf-8",
)
# Do not wipe historical classify when backlog is already 0 after fixes.
classify_path = OUT / "A2_3071_HAND_PAGO_CLASSIFY.json"
classify_payload = {
    "count": report["hand_pago_count"],
    "safe_mark_count": report["safe_mark_count"],
    "leave_count": report["leave_count"],
    "classifications": [
        {k: v for k, v in c.items() if k != "raw"} for c in classifications
    ],
}
if report["hand_pago_count"] == 0 and classify_path.exists():
    try:
        prev = json.loads(classify_path.read_text(encoding="utf-8"))
    except Exception:
        prev = {}
    if int(prev.get("count") or 0) > 0:
        (OUT / "A2_3071_HAND_PAGO_BACKLOG_NOW.json").write_text(
            json.dumps(classify_payload, indent=2, default=str),
            encoding="utf-8",
        )
    else:
        classify_path.write_text(
            json.dumps(classify_payload, indent=2, default=str), encoding="utf-8"
        )
else:
    classify_path.write_text(
        json.dumps(classify_payload, indent=2, default=str), encoding="utf-8"
    )
print(
    json.dumps(
        {
            "dpd_cols": len(report["dpd_columns"]),
            "dpd_triggers": len(report["dpd_triggers"]),
            "hand": report["hand_pago_count"],
            "safe": report["safe_mark_count"],
            "leave": report["leave_count"],
        },
        indent=2,
    )
)
conn.close()
