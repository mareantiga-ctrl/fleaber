#!/usr/bin/env python3
"""Dinheiro cluster triage: stripe_checkout_events idempotency + money LM map."""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = ROOT / "tool/reports/mission-321/provas/dinheiro_triage_321.json"
CLS = ROOT / "tool/reports/mission-321/E373_LM_CLASSIFICATION_321.json"

conn, where = connect()
cur = conn.cursor()
cur.execute(
    """
    select column_name, data_type
    from information_schema.columns
    where table_schema='public' and table_name='stripe_checkout_events'
    order by ordinal_position
    """
)
cols = [{"name": r[0], "type": r[1]} for r in cur.fetchall()]
cur.execute(
    """
    select indexname, indexdef
    from pg_indexes
    where schemaname='public' and tablename='stripe_checkout_events'
    order by 1
    """
)
indexes = [{"name": r[0], "def": r[1]} for r in cur.fetchall()]
cur.execute(
    """
    select event, count(*)::int
    from public.stripe_checkout_events
    where created_at > now() - interval '30 days'
    group by 1 order by 2 desc
    limit 20
    """
)
events = {r[0]: r[1] for r in cur.fetchall()}

# wallet / refund orphan probes
cur.execute(
    """
    select count(*)::int from public.orders
    where status::text ilike '%pago%'
      and coalesce(stripe_refund_id,'') <> ''
      and status::text not ilike '%reembols%'
      and created_at > now() - interval '90 days'
    """
)
pago_with_refund_id = cur.fetchone()[0]

cur.execute(
    """
    select to_regclass('public.wallet_ledger') is not null,
           to_regclass('public.wallet_entries') is not null,
           to_regclass('public.seller_wallet_ledger') is not null
    """
)
wallet_tables = list(cur.fetchone())

conn.close()

cls = json.loads(CLS.read_text(encoding="utf-8"))
dinheiro = []
for bucket in ("code_priority", "code_candidate", "needs_triage", "owner_assist_retest"):
    for row in cls.get(bucket, []) if isinstance(cls.get(bucket), list) else []:
        # classification json structure: summary + lists of objects
        pass

# Flatten from md-like structure in json
def walk(obj, acc):
    if isinstance(obj, dict):
        if "id" in obj and "modulo" in obj:
            mod = str(obj.get("modulo") or "")
            if "Dinheiro" in mod or "Stripe" in mod or "carteira" in mod or "reembolso" in mod:
                acc.append(obj)
        for v in obj.values():
            walk(v, acc)
    elif isinstance(obj, list):
        for v in obj:
            walk(v, acc)

walk(cls, dinheiro)
# unique by id
seen = set()
uniq = []
for d in dinheiro:
    if d["id"] not in seen:
        seen.add(d["id"])
        uniq.append({"id": d["id"], "modulo": d.get("modulo"), "func": d.get("func"), "bucket_hint": d.get("bucket")})

out = {
    "where": where,
    "stripe_checkout_events_cols": cols,
    "stripe_checkout_events_indexes": indexes,
    "has_event_id_col": any(c["name"] == "event_id" for c in cols),
    "events_30d": events,
    "pago_with_refund_id_not_reembols_90d": pago_with_refund_id,
    "wallet_tables": wallet_tables,
    "dinheiro_lms": uniq,
    "dinheiro_n": len(uniq),
}
OUT.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
print(json.dumps(out, indent=2, default=str)[:5000])
