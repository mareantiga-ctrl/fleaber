# -*- coding: utf-8 -*-
import importlib.util
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
spec = importlib.util.spec_from_file_location("z", ROOT / "tool/run_zip144_2_stripe_e2e_prod.py")
z = importlib.util.module_from_spec(spec)
spec.loader.exec_module(z)
z.load_env()
conn, Cur = z.pg()
cur = conn.cursor(cursor_factory=Cur)
for t in ["commerce_checkout_holds", "chats", "commerce_checkout_attempts"]:
    cur.execute(
        "select column_name from information_schema.columns where table_schema='public' and table_name=%s order by ordinal_position",
        (t,),
    )
    print(t, [r["column_name"] for r in cur.fetchall()])
cur.execute(
    "select column_name from information_schema.columns where table_schema='public' and table_name='orders' and (column_name like %s or column_name like %s) order by 1",
    ("%checkout%", "%attempt%"),
)
print("orders_checkoutish", [r["column_name"] for r in cur.fetchall()])
conn.close()
