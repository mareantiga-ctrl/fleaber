#!/usr/bin/env python3
"""LM-01377 — list anon-executable SECDEF batata_* that look money/write risky."""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\anon_secdef_risky_321.json"
)

RISKY = (
    "refund",
    "payout",
    "wallet",
    "stripe",
    "order",
    "checkout",
    "hold",
    "stock",
    "qty",
    "delete",
    "ban",
    "admin",
    "finance",
    "commission",
    "release",
    "consume",
    "expire",
    "ship",
    "dpd",
)

conn, where = connect()
cur = conn.cursor()
cur.execute(
    """
    select p.proname, pg_get_function_identity_arguments(p.oid) as args,
           prosecdef
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.prosecdef
      and has_function_privilege('anon', p.oid, 'EXECUTE')
      and p.proname like 'batata_%'
    order by 1
    """
)
all_anon = [{"name": r[0], "args": r[1]} for r in cur.fetchall()]
risky = [
    x
    for x in all_anon
    if any(k in x["name"].lower() for k in RISKY)
]
# Sample: check if body has auth.uid / role gate
gated = []
ungated = []
for x in risky[:80]:
    try:
        cur.execute(
            "select pg_get_functiondef((%s || '(' || %s || ')')::regprocedure)",
            (f"public.{x['name']}", x["args"]),
        )
        body = cur.fetchone()[0]
    except Exception as e:
        conn.rollback()
        ungated.append({**x, "err": str(e)[:120]})
        continue
    has_gate = any(
        s in body
        for s in (
            "auth.uid()",
            "auth.role()",
            "service_role",
            "batata_is_admin",
            "raise exception",
            "jwt",
        )
    )
    (gated if has_gate else ungated).append(
        {**x, "has_gate_heuristic": has_gate, "len": len(body)}
    )

out = {
    "where": where,
    "anon_batata_secdef_n": len(all_anon),
    "risky_name_n": len(risky),
    "risky_names": [x["name"] for x in risky],
    "gated_sample_n": len(gated),
    "ungated_sample": ungated[:30],
}
conn.close()
OUT.write_text(json.dumps(out, indent=2), encoding="utf-8")
print(json.dumps({k: out[k] for k in ("where", "anon_batata_secdef_n", "risky_name_n", "ungated_sample")}, indent=2)[:4500])
print("risky_names sample", out["risky_names"][:40])
