import importlib.util
from pathlib import Path

p = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-293.2\A2\_scripts\cred_pg.py")
spec = importlib.util.spec_from_file_location("c", p)
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
conn = m.connect(read_only=True)
for table in ("wallets", "wallet_transactions", "profiles", "orders"):
    rows = m.q(
        conn,
        """
        SELECT column_name FROM information_schema.columns
        WHERE table_schema='public' AND table_name=%s
        ORDER BY ordinal_position
        """,
        (table,),
    )
    print(table, [r["column_name"] for r in rows])
conn.close()
