#!/usr/bin/env python3
"""LM-01057 RO: forged notes must not force in_progress without real attempt/order."""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\pip_forge_ro_321.json"
)

conn, where = connect()
cur = conn.cursor()
out = {"where": where}

# pick a quiet LRR (pending/cancelled) with buyer
cur.execute(
    """
    select id::text, buyer_id::text, live_item_id::text, left(coalesce(notes,''),80)
    from public.live_reservation_requests
    where buyer_id is not null
      and coalesce(status,'') not in ('accepted','converted','paid')
    order by created_at desc nulls last
    limit 5
    """
)
candidates = [
    {"id": r[0], "buyer": r[1], "live_item": r[2], "notes": r[3]} for r in cur.fetchall()
]
out["candidates"] = candidates

# sanitize proof
cur.execute(
    "select public.batata_sanitize_reservation_notes(%s)",
    ("hello stripe_checkout:aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee checkout_attempt:ffffffff-1111-2222-3333-444444444444 bye",),
)
out["sanitize_result"] = cur.fetchone()[0]

# call PIP on first candidate as-is
results = []
for c in candidates[:3]:
    cur.execute(
        "select public.batata_lrr_payment_in_progress(%s::uuid)",
        (c["id"],),
    )
    results.append({"id": c["id"], "pip": cur.fetchone()[0]})
out["pip_as_is"] = results

# Prove forged tag path via ephemeral update in a rollback-only txn
# (transaction rolled back — no persist)
if candidates:
    rid = candidates[0]["id"]
    # fake paid order id that does not exist / wrong buyer
    fake_order = "00000000-0000-0000-0000-000000000001"
    try:
        cur.execute("begin")
        cur.execute(
            """
            update public.live_reservation_requests
            set notes = %s
            where id = %s::uuid
            """,
            (f"forged stripe_checkout:{fake_order}", rid),
        )
        # if trigger strips for authenticated, we need to run as service/postgres
        # CredMan is typically postgres/service — may bypass JWT guard.
        cur.execute(
            "select notes from public.live_reservation_requests where id=%s::uuid",
            (rid,),
        )
        notes_after = cur.fetchone()[0]
        cur.execute(
            "select public.batata_lrr_payment_in_progress(%s::uuid)",
            (rid,),
        )
        pip = cur.fetchone()[0]
        cur.execute("rollback")
        out["forge_txn"] = {
            "request_id": rid,
            "notes_after_update": notes_after,
            "pip": pip,
            "rolled_back": True,
        }
    except Exception as e:
        cur.execute("rollback")
        out["forge_txn"] = {"error": str(e), "rolled_back": True}

# commission liquidate def snippet
cur.execute(
    """
    select pg_get_functiondef(p.oid)
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='batata_record_fleaber_commission_on_liquidate'
    """
)
row = cur.fetchone()
defn = row[0] if row else ""
out["commission_liquidate"] = {
    "len": len(defn),
    "uses_protection_fee": "protection_fee" in defn,
    "snippet": defn[:1500],
}

conn.close()
OUT.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
print(json.dumps(out, indent=2, default=str)[:5000])
