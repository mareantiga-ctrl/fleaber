#!/usr/bin/env python3
"""A1-307.1: orphan CS inventory + guest settle sample + cancel-notif smoke (RO + safe)."""
from __future__ import annotations

import json
import subprocess
from decimal import Decimal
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


def ser(o):
    if hasattr(o, "isoformat"):
        return o.isoformat()
    if isinstance(o, Decimal):
        return float(o)
    raise TypeError(type(o))


# Orphan risk: cancelled/expired with open-looking cs_ still set
cur.execute(
    """
    select id::text, status, buyer_id::text, seller_id::text,
           stripe_checkout_session_id, amount_paid_cents,
           stripe_payment_intent_id, price_total, created_at
    from public.orders
    where stripe_checkout_session_id like 'cs_%'
      and lower(trim(status)) in (
        'cancelado','cancelled','canceled','cancelado_reembolsado','expirado','expired'
      )
    order by created_at desc
    limit 30
    """
)
orphan_cs = cur.fetchall()

# Unpaid with cs_ (potential abandon residue)
cur.execute(
    """
    select id::text, status, buyer_id::text,
           stripe_checkout_session_id, amount_paid_cents, price_total, created_at
    from public.orders
    where stripe_checkout_session_id like 'cs_%'
      and lower(trim(status)) in (
        'reserva_pendente','reservado','pendente','aguarda_confirmacao','aguarda_pagamento'
      )
      and coalesce(amount_paid_cents,0)=0
    order by created_at desc
    limit 30
    """
)
unpaid_open_cs = cur.fetchall()

# Guest settle recovery sample (0b76fb11 from 303)
cur.execute(
    """
    select id::text, status, buyer_id::text, amount_paid_cents,
           stock_units_applied, stripe_payment_intent_id,
           stripe_checkout_session_id, price_total, created_at
    from public.orders
    where id::text like '0b76fb11%'
       or stripe_payment_intent_id like 'pi_3UhNU3%'
    limit 5
    """
)
guest_sample = cur.fetchall()

# RPC cancel unpaid exists
cur.execute(
    """
    select proname from pg_proc
    where proname='batata_commerce_cancel_unpaid_order'
    """
)
cancel_rpc = [r["proname"] for r in cur.fetchall()]

# Anon product read smoke (GRANT still present)
cur.execute(
    """
    select has_function_privilege('anon','public.batata_is_admin()','EXECUTE') as anon_exec
    """
)
anon_admin = cur.fetchone()

# Marketplace visibility: products table column may not be hub_published —
# count unsold with price as coarse smoke only.
cur.execute(
    """
    select count(*)::int as n
    from public.products
    where coalesce(is_sold,false)=false
      and coalesce(price,0) > 0
    """
)
products_unsold = cur.fetchone()

evidence = {
    "orphan_cs_on_cancelled": [dict(r) for r in orphan_cs],
    "orphan_cs_count": len(orphan_cs),
    "unpaid_with_cs": [dict(r) for r in unpaid_open_cs],
    "unpaid_with_cs_count": len(unpaid_open_cs),
    "guest_sample_0b76fb11": [dict(r) for r in guest_sample],
    "cancel_unpaid_rpc": cancel_rpc,
    "anon_batata_is_admin_execute": anon_admin["anon_exec"] if anon_admin else None,
    "products_unsold_with_price": products_unsold["n"] if products_unsold else None,
    "notes": [
        "Orphan CS on cancelled: Edge expire + refund path must cover pay-after-cancel.",
        "Fresh guest E2E still needs Hosted Checkout Pay (owner) if automated card unavailable.",
        "CPI redeployed 307.1 with resume live-retrieve + DEFAULT-QTY fail-closed.",
        "Used A2_OPS_ACCESS_FOR_A1 CredMan pooler path (MCP catalog empty expected).",
    ],
}

(OUT / "A1_ORPHAN_CS_GUEST_PROBE.json").write_text(
    json.dumps(evidence, indent=2, default=ser), encoding="utf-8"
)
print("orphan_cancelled_cs", len(orphan_cs))
print("unpaid_cs", len(unpaid_open_cs))
print("guest_rows", len(guest_sample))
print("anon_exec", evidence["anon_batata_is_admin_execute"])
print("products_unsold", evidence["products_unsold_with_price"])
conn.close()
