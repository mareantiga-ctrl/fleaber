#!/usr/bin/env python3
"""LM-01344 — stripe_webhook_events vs stripe_checkout_events idempotency."""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\stripe_event_ledger_321.json"
)

conn, where = connect()
cur = conn.cursor()
out = {"where": where}
for t in ("stripe_webhook_events", "stripe_checkout_events"):
    cur.execute(
        """
        select to_regclass(%s) is not null
        """,
        (f"public.{t}",),
    )
    exists = cur.fetchone()[0]
    info = {"exists": exists}
    if exists:
        cur.execute(
            """
            select column_name from information_schema.columns
            where table_schema='public' and table_name=%s order by ordinal_position
            """,
            (t,),
        )
        info["cols"] = [r[0] for r in cur.fetchall()]
        cur.execute(
            """
            select indexname, indexdef from pg_indexes
            where schemaname='public' and tablename=%s order by 1
            """,
            (t,),
        )
        info["indexes"] = [{"name": r[0], "def": r[1]} for r in cur.fetchall()]
        cur.execute(f"select count(*)::int from public.{t}")
        info["n"] = cur.fetchone()[0]
    out[t] = info

# Add stripe_event_id to checkout_events for audit trail alignment (nullable unique)
if "stripe_event_id" not in out["stripe_checkout_events"].get("cols", []):
    cur.execute(
        """
        alter table public.stripe_checkout_events
          add column if not exists stripe_event_id text;
        create unique index if not exists stripe_checkout_events_stripe_event_id_uidx
          on public.stripe_checkout_events (stripe_event_id)
          where nullif(trim(stripe_event_id), '') is not null;
        """
    )
    conn.commit()
    out["added_stripe_event_id_to_checkout_events"] = True
else:
    out["added_stripe_event_id_to_checkout_events"] = False

# Backfill from detail jsonb where present
cur.execute(
    """
    update public.stripe_checkout_events
    set stripe_event_id = nullif(trim(detail->>'stripe_event_id'), '')
    where stripe_event_id is null
      and nullif(trim(detail->>'stripe_event_id'), '') is not null
    """
)
out["backfilled_from_detail"] = cur.rowcount
conn.commit()

cur.execute(
    """
    select column_name from information_schema.columns
    where table_schema='public' and table_name='stripe_checkout_events'
      and column_name='stripe_event_id'
    """
)
out["checkout_has_col_now"] = cur.fetchone() is not None
cur.execute(
    """
    select indexdef from pg_indexes
    where schemaname='public' and indexname='stripe_checkout_events_stripe_event_id_uidx'
    """
)
r = cur.fetchone()
out["unique_index"] = r[0] if r else None

# webhook ledger unique?
wh = out.get("stripe_webhook_events", {})
out["webhook_ledger_has_unique_event"] = any(
    "stripe_event_id" in (i.get("def") or "") and "UNIQUE" in (i.get("def") or "").upper()
    for i in wh.get("indexes", [])
)

conn.close()
OUT.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
print(json.dumps(out, indent=2, default=str)[:5000])
