import sys, json
from pathlib import Path
ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect
conn, w = connect()
c = conn.cursor()
# Fix hold status: active vs held
c.execute("select status, count(*) from public.commerce_checkout_holds group by 1 order by 2 desc")
print("hold_status_all", c.fetchall())
c.execute("""
select count(*) from public.commerce_checkout_holds
where status='active' and released_at is null and consumed_at is null
""")
print("active_unreleased", c.fetchone()[0])
c.execute("""
select count(*) from public.commerce_checkout_holds
where status='active' and released_at is null and expires_at < now()
""")
print("active_past_expiry", c.fetchone()[0])

# RLS policies for anon on products
c.execute("""
select polname, polcmd, pg_get_expr(polqual, polrelid) as using_expr,
       pg_get_expr(polwithcheck, polrelid) as check_expr,
       polroles::regrole[]
from pg_policy
where polrelid = 'public.products'::regclass
order by 1
""")
print("products_policies:")
for r in c.fetchall():
  print(" ", r[0], r[1], "roles", r[4])
  print("   using", (r[2] or "")[:120])
  print("   check", (r[3] or "")[:120])

# Can anon actually update a product? probe with set role
c.execute("select id from public.products limit 1")
pid = c.fetchone()[0]
c.execute("begin")
try:
  c.execute("set local role anon")
  c.execute("set local request.jwt.claim.role = 'anon'")
  try:
    c.execute("update public.products set title = title where id = %s returning id", (pid,))
    rows = c.fetchall()
    print("anon_update_products_rows", len(rows))
  except Exception as e:
    print("anon_update_products_err", type(e).__name__, str(e)[:200])
  c.execute("rollback")
except Exception as e:
  print("role_err", e)
  c.execute("rollback")

# oversell: inventory function?
c.execute("""
select p.proname, pg_get_function_identity_arguments(p.oid)
from pg_proc p join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public' and (p.proname ilike '%hold%' or p.proname ilike '%oversell%' or p.proname ilike '%stock%')
order by 1 limit 40
""")
print("stock_fns", c.fetchall()[:30])
conn.close()
