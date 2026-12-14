#!/usr/bin/env python3
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\offer_guard_live_321.sql"
)

conn, _ = connect()
cur = conn.cursor()
cur.execute(
    "select pg_get_functiondef('public.batata_product_offers_guard_authority()'::regprocedure)"
)
body = cur.fetchone()[0]
OUT.write_text(body, encoding="utf-8")
print("len", len(body))
print("has invalid_offer", "invalid_offer_amount" in body)
print("has 0.40", "0.40" in body)
# print first 80 lines
for i, line in enumerate(body.splitlines()[:80], 1):
    print(f"{i:03d}|{line}")
conn.close()
