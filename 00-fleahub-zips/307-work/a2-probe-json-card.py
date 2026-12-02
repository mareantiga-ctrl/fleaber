#!/usr/bin/env python3
from __future__ import annotations
import subprocess
from pathlib import Path
import psycopg2

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
PS = (ROOT / "tool/reports/mission-302/_dump_chat_guard.py").read_text(encoding="utf-8")
start = PS.index('PS = r"""') + len('PS = r"""')
end = PS.index('"""', start)
pw = subprocess.check_output(["powershell", "-NoProfile", "-Command", PS[start:end]], text=True).strip()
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
cur.execute(
    "select pg_get_functiondef(oid) from pg_proc where proname='batata_chat_messages_assert_json_card' limit 1"
)
src = cur.fetchone()[0]
out = ROOT / "00-fleahub-zips/307-work/a2-provas/A2_307_ASSERT_JSON_CARD.sql.txt"
out.write_text(src, encoding="utf-8")
print("len", len(src))
for needle in [
    "reservation_order_shipped",
    "reservation_order_completed",
    "dpd_",
    "allowed_kinds",
    "v_kind",
]:
    print(needle, src.lower().count(needle.lower()))
# extract around kind checks
low = src.lower()
i = low.find("case")
print(src[max(0, i) : max(0, i) + 1800])
conn.close()
