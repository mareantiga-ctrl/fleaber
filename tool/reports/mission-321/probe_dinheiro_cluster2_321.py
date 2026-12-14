#!/usr/bin/env python3
"""Dinheiro cluster2: notes PIP, cancelado paid, substring stripe, commission."""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\dinheiro_cluster2_321.json"
)

conn, where = connect()
cur = conn.cursor()
out = {"where": where}

cur.execute(
    """
    select tgname from pg_trigger
    where tgrelid='public.live_reservation_requests'::regclass and not tgisinternal
      and tgname ilike '%notes%'
    order by 1
    """
)
out["lrr_notes_trigs"] = [r[0] for r in cur.fetchall()]

cur.execute(
    """
    select p.proname, pg_get_functiondef(p.oid)
    from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public'
      and p.proname in (
        'batata_lrr_payment_in_progress',
        'batata_sanitize_reservation_notes',
        'batata_lrr_guard_notes_client'
      )
    order by 1
    """
)
fns = {}
for name, defn in cur.fetchall():
    d = defn or ""
    fns[name] = {
        "len": len(d),
        "uses_notes_tag": "stripe_checkout:" in d,
        "uses_attempts": "commerce_checkout_attempt" in d or "checkout_attempt" in d,
        "snippet": d[:1200],
    }
out["pip_fns"] = fns

cur.execute(
    """
    select id::text, status::text, amount_paid_cents,
           left(coalesce(stripe_payment_intent_id,''),24) as pi,
           left(coalesce(stripe_checkout_session_id,''),24) as cs,
           left(coalesce(stripe_refund_id,''),24) as ref,
           payment_method, created_at::text
    from public.orders
    where status::text = 'cancelado'
      and coalesce(amount_paid_cents,0) > 0
      and coalesce(stripe_refund_id,'') = ''
      and created_at > now() - interval '90 days'
    order by created_at desc
    limit 15
    """
)
out["cancelado_paid_no_refund"] = [
    {
        "id": r[0],
        "status": r[1],
        "amount_paid_cents": r[2],
        "pi": r[3],
        "cs": r[4],
        "ref": r[5],
        "pm": r[6],
        "created_at": r[7],
    }
    for r in cur.fetchall()
]

# pago without stripe ids
cur.execute(
    """
    select count(*)::int
    from public.orders
    where status::text = 'pago'
      and coalesce(stripe_payment_intent_id,'') = ''
      and coalesce(stripe_checkout_session_id,'') = ''
    """
)
out["pago_no_stripe_ids"] = cur.fetchone()[0]

# payment_processing currently
cur.execute(
    """
    select count(*)::int
    from public.commerce_checkout_attempts
    where status::text = 'payment_processing'
    """
)
out["attempts_payment_processing_now"] = cur.fetchone()[0]

# commission / protection fee columns presence
cur.execute(
    """
    select column_name
    from information_schema.columns
    where table_schema='public' and table_name='orders'
      and (
        column_name ilike '%commission%'
        or column_name ilike '%protection%'
        or column_name ilike '%platform_fee%'
        or column_name ilike '%fee%'
      )
    order by 1
    """
)
out["fee_cols"] = [r[0] for r in cur.fetchall()]

# substring-ish stripe ids in ledger (prefix-only / too short)
cur.execute(
    """
    select count(*)::int as short_pi
    from public.orders
    where coalesce(stripe_payment_intent_id,'') <> ''
      and length(stripe_payment_intent_id) < 20
    """
)
out["short_pi_ids"] = cur.fetchone()[0]

cur.execute(
    """
    select id::text, stripe_payment_intent_id, stripe_checkout_session_id, status::text
    from public.orders
    where (
      (coalesce(stripe_payment_intent_id,'') <> '' and stripe_payment_intent_id not like 'pi_%')
      or (coalesce(stripe_checkout_session_id,'') <> '' and stripe_checkout_session_id not like 'cs_%')
    )
    and created_at > now() - interval '180 days'
    limit 20
    """
)
out["non_prefix_stripe_ids"] = [
    {"id": r[0], "pi": r[1], "cs": r[2], "status": r[3]} for r in cur.fetchall()
]

conn.close()
OUT.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
print(json.dumps({k: v for k, v in out.items() if k != "pip_fns"}, indent=2, default=str)[:6000])
print("--- pip ---")
for k, v in out["pip_fns"].items():
    print(k, "notes_tag=", v["uses_notes_tag"], "attempts=", v["uses_attempts"], "len=", v["len"])
