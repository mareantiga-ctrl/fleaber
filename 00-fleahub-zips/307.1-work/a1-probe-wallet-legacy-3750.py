#!/usr/bin/env python3
"""A1-307.1: investigate legacy €37.50 wallet pending ghosts (read-only)."""
from __future__ import annotations

import json
import subprocess
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = ROOT / "00-fleahub-zips" / "307.1-work" / "provas"
OUT.mkdir(parents=True, exist_ok=True)

PS = (ROOT / "tool/reports/mission-302/_dump_chat_guard.py").read_text(encoding="utf-8")
start = PS.index('PS = r"""') + len('PS = r"""')
end = PS.index('"""', start)
pw = subprocess.check_output(["powershell", "-NoProfile", "-Command", PS[start:end]], text=True).strip()

import psycopg2
from psycopg2.extras import RealDictCursor

conn = psycopg2.connect(
    host="aws-1-eu-west-1.pooler.supabase.com",
    port=5432,
    dbname="postgres",
    user="postgres.bpmpkzwnrbmuqnhgdscf",
    password=pw,
    sslmode="require",
)
cur = conn.cursor(cursor_factory=RealDictCursor)

# Seller cited in 301.1 A2 for 37.50 phantom
SELLER = "06ed6f36-%"
cur.execute(
    """
    select id::text, seller_id::text, buyer_id::text, status, payment_method,
           price_total, amount_paid_cents, stripe_payment_intent_id,
           stripe_checkout_session_id, wallet_release_processed_at,
           created_at, product_id::text
    from public.orders
    where seller_id::text like %s
      and status in ('pago','enviado','em_devolucao')
      and wallet_release_processed_at is null
      and coalesce(amount_paid_cents, 0) = 0
      and nullif(trim(coalesce(stripe_payment_intent_id,'')), '') is null
    order by created_at
    """,
    (SELLER,),
)
rows = cur.fetchall()
# Also find any retained that sum near 37.50 for that seller
cur.execute(
    """
    select id::text, status, payment_method, price_total, amount_paid_cents,
           stripe_payment_intent_id, created_at
    from public.orders
    where seller_id::text like %s
      and status in ('pago','enviado','em_devolucao')
      and wallet_release_processed_at is null
    order by created_at
    """,
    (SELLER,),
)
all_pending = cur.fetchall()
sum_price = sum(float(r["price_total"] or 0) for r in all_pending)
sum_ghost = sum(float(r["price_total"] or 0) for r in rows)

# Broader: any seller with unpaid pago/enviado ghosts
cur.execute(
    """
    select seller_id::text,
           count(*) as n,
           round(sum(coalesce(price_total,0))::numeric, 2) as sum_eur
    from public.orders
    where status in ('pago','enviado','em_devolucao')
      and wallet_release_processed_at is null
      and coalesce(amount_paid_cents, 0) = 0
      and nullif(trim(coalesce(stripe_payment_intent_id,'')), '') is null
    group by 1
    having sum(coalesce(price_total,0)) > 0
    order by sum_eur desc
    limit 20
    """
)
ghost_sellers = cur.fetchall()

evidence = {
    "seller_prefix": "06ed6f36",
    "ghost_orders_no_payment_authority": [dict(r) for r in rows],
    "ghost_sum_eur": float(sum_ghost),
    "all_pending_count": len(all_pending),
    "all_pending_sum_eur": float(sum_price),
    "ghost_sellers_top": [dict(r) for r in ghost_sellers],
    "recommendation": (
        "UI filter (307) hides Seguro without PI/cents. "
        "These rows need per-order owner/Master decision — no mass force, "
        "no arbitrary wallet balance edit."
    ),
}
# JSON serialize dates
def ser(o):
    if hasattr(o, "isoformat"):
        return o.isoformat()
    try:
        from decimal import Decimal
        if isinstance(o, Decimal):
            return float(o)
    except Exception:
        pass
    raise TypeError(type(o))

(OUT / "A1_WALLET_LEGACY_3750.json").write_text(
    json.dumps(evidence, indent=2, default=ser), encoding="utf-8"
)
print("ghost_count", len(rows), "sum", sum_ghost)
print("pending_all", len(all_pending), "sum", sum_price)
print("ghost_sellers", len(ghost_sellers))
conn.close()
