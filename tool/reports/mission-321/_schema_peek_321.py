#!/usr/bin/env python3
import sys
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect  # noqa: E402

conn, where = connect()
print("where", where)
cur = conn.cursor()
cur.execute(
    """
    select column_name from information_schema.columns
    where table_schema='public' and table_name='products'
      and (column_name ilike '%hold%' or column_name ilike '%held%'
           or column_name ilike '%reserv%' or column_name ilike '%qty%')
    order by 1
    """
)
print("products qty/hold", cur.fetchall())
cur.execute(
    """
    select table_name from information_schema.tables
    where table_schema='public' and (
      table_name ilike '%attempt%' or table_name ilike '%checkout%'
      or table_name ilike '%hold%' or table_name ilike '%reserv%')
    order by 1
    """
)
print("tables", cur.fetchall())
for t in ("checkout_sessions", "payment_attempts", "checkout_attempts", "orders"):
    cur.execute(
        """
        select 1 from information_schema.tables
        where table_schema='public' and table_name=%s
        """,
        (t,),
    )
    if not cur.fetchone():
        print(t, "MISSING")
        continue
    cur.execute(
        """
        select column_name from information_schema.columns
        where table_schema='public' and table_name=%s
        order by 1
        """,
        (t,),
    )
    cols = [r[0] for r in cur.fetchall()]
    interesting = [
        c
        for c in cols
        if any(x in c for x in ("status", "stripe", "paid", "attempt", "hold", "qty", "at"))
    ]
    print(t, "interesting", interesting[:50])
conn.close()
