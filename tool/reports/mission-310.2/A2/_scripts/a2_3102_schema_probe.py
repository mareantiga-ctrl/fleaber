import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from a2_3102_investigate import connect_prod

conn, via = connect_prod()
print("via", via)
cur = conn.cursor()
cur.execute(
    """
    select table_name from information_schema.tables
    where table_schema='public' and (
      table_name ilike '%verified%op%'
      or table_name ilike '%orphan%'
      or table_name='wallet_transactions'
    )
    order by 1
    """
)
print("tables", [r[0] for r in cur.fetchall()])
cur.execute(
    """
    select column_name from information_schema.columns
    where table_schema='public' and table_name='wallet_transactions'
    order by 1
    """
)
print("wtx", [r[0] for r in cur.fetchall()])
cur.execute(
    """
    select count(*)::int,
           coalesce(sum(greatest(amount_received_cents-amount_refunded_cents,0)),0)::int
    from stripe_orphan_payment_intents where mission_tag='310.2'
    """
)
print("orphan", cur.fetchone())
conn.close()
