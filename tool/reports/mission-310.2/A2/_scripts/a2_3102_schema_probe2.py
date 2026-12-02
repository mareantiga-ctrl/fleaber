import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from a2_3102_investigate import connect_prod

conn, _ = connect_prod()
cur = conn.cursor()
cur.execute(
    """
    select column_name from information_schema.columns
    where table_schema='public' and table_name='batata_stripe_verified_ops'
    order by 1
    """
)
print("verified_ops", [r[0] for r in cur.fetchall()])
conn.close()
