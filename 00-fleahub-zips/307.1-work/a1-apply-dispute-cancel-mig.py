#!/usr/bin/env python3
"""A1-307.1: apply dispute uploads grant + cancel-notif mig via CredMan pooler."""
from __future__ import annotations

import json
import subprocess
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
SQL = (
    ROOT
    / "supabase"
    / "migrations"
    / "20261201120000_c1_307_a1_dispute_cancel_notif_batata.sql"
).read_text(encoding="utf-8")
OUT = ROOT / "00-fleahub-zips" / "307.1-work" / "provas"
OUT.mkdir(parents=True, exist_ok=True)

PS = (ROOT / "tool/reports/mission-302/_dump_chat_guard.py").read_text(encoding="utf-8")
start = PS.index('PS = r"""') + len('PS = r"""')
end = PS.index('"""', start)
pw = subprocess.check_output(["powershell", "-NoProfile", "-Command", PS[start:end]], text=True).strip()
if not pw:
    raise SystemExit("no CredMan FleaberProdPostgres")

import psycopg2

conn = psycopg2.connect(
    host="aws-1-eu-west-1.pooler.supabase.com",
    port=5432,
    dbname="postgres",
    user="postgres.bpmpkzwnrbmuqnhgdscf",
    password=pw,
    sslmode="require",
)
conn.autocommit = True
cur = conn.cursor()
cur.execute(SQL)
print("applied migration OK")

evidence: dict = {"applied": True, "checks": {}}

cur.execute(
    """
    select has_table_privilege('service_role','public.stripe_dispute_evidence_uploads','INSERT') as ins,
           has_table_privilege('service_role','public.stripe_dispute_evidence_uploads','SELECT') as sel,
           has_table_privilege('service_role','public.stripe_dispute_evidence_uploads','UPDATE') as upd
    """
)
row = cur.fetchone()
evidence["checks"]["uploads_grants"] = {
    "insert": row[0],
    "select": row[1],
    "update": row[2],
}
print("uploads_grants", row)

cur.execute(
    """
    select pg_get_functiondef(p.oid)
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname='public' and p.proname='batata_orders_retract_reservation_notifs'
    order by p.oid desc limit 1
    """
)
fn = cur.fetchone()
body = fn[0] if fn else ""
evidence["checks"]["cancel_notif_fn"] = {
    "present": bool(body),
    "emits_cancelled_buyer": "reservation_cancelled_buyer" in body,
    "emits_cancelled_seller": "reservation_cancelled_seller" in body,
}
print("cancel_notif", evidence["checks"]["cancel_notif_fn"])

(OUT / "A1_MIG_DISPUTE_CANCEL_APPLY.json").write_text(
    json.dumps(evidence, indent=2), encoding="utf-8"
)
conn.close()
print("evidence written")
