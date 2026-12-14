import sys, json
from pathlib import Path
ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect
conn, w = connect()
c = conn.cursor()
tables = [
  "product_offers","product_bundles","seller_bundle_discounts",
  "live_reservation_requests","favorites","follows","reviews",
  "wallets","wallet_transactions","wallet_payout_ledger",
  "stripe_checkout_events","order_disputes","order_dispute_replies",
  "live_items","live_tips","user_notifications","profiles",
]
for t in tables:
  c.execute("""
  select polname, polcmd,
    exists (
      select 1 from unnest(polroles) r
      join pg_roles rol on rol.oid=r where rol.rolname='anon'
    ) as has_anon,
    (polroles = '{}'::oid[]) as all_roles
  from pg_policy where polrelid = %s::regclass
  """, (f"public.{t}",))
  pols = c.fetchall()
  write = [p for p in pols if p[1] in ('a','w','d','*')]
  print(t, "write_pols", [(p[0],p[1],"anon" if p[2] else ("PUBLIC" if p[3] else "other")) for p in write])
conn.close()
