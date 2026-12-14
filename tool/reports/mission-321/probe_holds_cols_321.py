#!/usr/bin/env python3
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

conn, w = connect()
cur = conn.cursor()
cur.execute(
    """
    select column_name from information_schema.columns
    where table_schema='public' and table_name='commerce_checkout_holds'
    order by 1
    """
)
print("holds", [r[0] for r in cur.fetchall()])
cur.execute(
    """
    select column_name from information_schema.columns
    where table_schema='public' and table_name='orders'
      and (column_name ilike '%attempt%' or column_name ilike '%checkout%')
    order by 1
    """
)
print("order cols", [r[0] for r in cur.fetchall()])
conn.close()
