#!/usr/bin/env python3
"""Inspect batata_commerce_checkout_begin for anon gate + try REST rpc as anon."""
from __future__ import annotations

import json
import sys
import urllib.error
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\checkout_begin_gate_321.json"
)

conn, where = connect()
cur = conn.cursor()
cur.execute(
    """
    select p.oid::regprocedure::text, pg_get_functiondef(p.oid)
    from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='batata_commerce_checkout_begin'
    """
)
rows = cur.fetchall()
defs = []
for sig, body in rows:
    defs.append(
        {
            "sig": sig,
            "has_auth_uid": "auth.uid()" in body,
            "has_auth_role": "auth.role()" in body,
            "has_guest": "guest" in body.lower(),
            "has_service": "service_role" in body,
            "raises": "raise exception" in body.lower(),
            "snippet": [
                ln.strip()
                for ln in body.splitlines()
                if any(
                    k in ln.lower()
                    for k in (
                        "auth.",
                        "guest",
                        "service_role",
                        "raise",
                        "buyer",
                        "not authenticated",
                    )
                )
            ][:25],
        }
    )
conn.close()

env = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\live_ops_production.env")
anon = None
for line in env.read_text(encoding="utf-8").splitlines():
    if line.strip().startswith("SUPABASE_ANON_KEY"):
        anon = line.split("=", 1)[1].strip().strip('"').strip("'")
        break
base = "https://bpmpkzwnrbmuqnhgdscf.supabase.co"
# RPC call with empty payload — should fail closed
payload = json.dumps(
    {
        "p_lines": [],
        "p_shipping_method": "mao",
        "p_payment_rail": "stripe",
        "p_delivery": {},
        "p_live_id": None,
        "p_client_idempotency_key": "probe-321-underpay",
        "p_confirm_remainder": False,
        "p_guest_token": None,
    }
).encode()
req = urllib.request.Request(
    base + "/rest/v1/rpc/batata_commerce_checkout_begin",
    data=payload,
    method="POST",
    headers={
        "apikey": anon,
        "Authorization": f"Bearer {anon}",
        "Content-Type": "application/json",
        "Accept": "application/json",
        "Prefer": "return=representation",
    },
)
try:
    with urllib.request.urlopen(req, timeout=30) as resp:
        rpc = {"status": resp.status, "body": json.loads(resp.read().decode())}
except urllib.error.HTTPError as e:
    b = e.read().decode("utf-8", errors="replace")
    try:
        jb = json.loads(b)
    except Exception:
        jb = b[:400]
    rpc = {"status": e.code, "body": jb}

out = {"where": where, "defs": defs, "anon_rpc": rpc}
OUT.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
print(json.dumps(out, indent=2, default=str)[:5000])
