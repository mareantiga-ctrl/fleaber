#!/usr/bin/env python3
"""A2-307.1: fix each safe hand/pago via batata_seller_mark_hand_enviado (one-by-one).

No mass UPDATE. No money column edits. Uses seller JWT simulation + official RPC.
"""
from __future__ import annotations

import json
import subprocess
from pathlib import Path

import psycopg2
import psycopg2.extras

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = ROOT / "00-fleahub-zips" / "307.1-work" / "a2-provas"
OUT.mkdir(parents=True, exist_ok=True)

classify = json.loads(
    (OUT / "A2_3071_HAND_PAGO_CLASSIFY.json").read_text(encoding="utf-8")
)

PS = (ROOT / "tool/reports/mission-302/_dump_chat_guard.py").read_text(encoding="utf-8")
start = PS.index('PS = r"""') + len('PS = r"""')
end = PS.index('"""', start)
pw = subprocess.check_output(["powershell", "-NoProfile", "-Command", PS[start:end]], text=True).strip()

results = []
for c in classify["classifications"]:
    oid = c["id"]
    entry = {"id": oid, "planned_action": c["action"], "reason": c["reason"]}
    if c["action"] != "MARK_ENVIADO_VIA_RPC":
        entry["result"] = "SKIPPED"
        results.append(entry)
        continue

    # Fresh connection per order — individual commit boundary
    conn = psycopg2.connect(
        host="aws-1-eu-west-1.pooler.supabase.com",
        port=5432,
        dbname="postgres",
        user="postgres.bpmpkzwnrbmuqnhgdscf",
        password=pw,
        sslmode="require",
    )
    conn.autocommit = False
    cur = conn.cursor(cursor_factory=psycopg2.extras.RealDictCursor)
    try:
        cur.execute(
            "select id::text, status, seller_id::text, shipped_at::text, "
            "amount_paid_cents, price_total::float8 "
            "from orders where id=%s::uuid for update",
            (oid,),
        )
        before = dict(cur.fetchone())
        entry["before"] = before
        if before["status"] != "pago":
            entry["result"] = f"SKIP_STATUS_{before['status']}"
            conn.rollback()
            results.append(entry)
            conn.close()
            continue

        seller = before["seller_id"]
        cur.execute("select set_config('request.jwt.claim.sub', %s, true)", (seller,))
        cur.execute("select set_config('request.jwt.claim.role', 'authenticated', true)")
        cur.execute(
            "select set_config('request.jwt.claims', %s, true)",
            (json.dumps({"sub": seller, "role": "authenticated"}),),
        )
        cur.execute("set local role authenticated")
        cur.execute(
            "select public.batata_seller_mark_hand_enviado(%s::uuid) as r",
            (oid,),
        )
        rpc = cur.fetchone()["r"]
        entry["rpc"] = rpc
        cur.execute(
            "select status, shipped_at::text from orders where id=%s::uuid",
            (oid,),
        )
        after = dict(cur.fetchone())
        entry["after"] = after
        if isinstance(rpc, dict) and rpc.get("ok") is True and after.get("status") == "enviado":
            conn.commit()
            entry["result"] = "FIXED_ENVIADO"
        else:
            conn.rollback()
            entry["result"] = "RPC_FAIL_ROLLED_BACK"
    except Exception as e:
        conn.rollback()
        entry["result"] = "ERROR"
        entry["error"] = str(e)
    finally:
        conn.close()
    results.append(entry)
    print(oid[:8], entry["result"])

summary = {
    "mission": "307.1",
    "method": "individual batata_seller_mark_hand_enviado (seller JWT)",
    "mass_update": False,
    "fixed": sum(1 for r in results if r["result"] == "FIXED_ENVIADO"),
    "failed": sum(1 for r in results if r["result"] not in ("FIXED_ENVIADO", "SKIPPED", "SKIP_STATUS_enviado")),
    "results": results,
}
(OUT / "A2_3071_HAND_PAGO_FIX_RESULTS.json").write_text(
    json.dumps(summary, indent=2, default=str), encoding="utf-8"
)
print(json.dumps({k: summary[k] for k in ("fixed", "failed", "mass_update")}, indent=2))
