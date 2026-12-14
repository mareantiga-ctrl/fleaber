import sys, json
from pathlib import Path
ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect
conn, w = connect()
c = conn.cursor()
for t in ("chats", "chat_messages", "favorites"):
  c.execute("""
  select polname, polcmd,
    (select array_agg(r.rolname) from pg_roles r where r.oid = any(pol.polroles)) as roles
  from pg_policy pol
  where polrelid = %s::regclass
  order by 1
  """, (f"public.{t}",))
  print("====", t)
  for r in c.fetchall():
    print(" ", r)

# Does any policy allow anon write on chats/messages?
c.execute("""
select c.relname, p.polname, p.polcmd
from pg_policy p
join pg_class c on c.oid=p.polrelid
join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public' and c.relname in ('chats','chat_messages','products','favorites')
  and p.polcmd in ('a','w','d','*')
  and (
    p.polroles = '{0}'::oid[]  -- public
    or exists (select 1 from pg_roles r where r.oid=any(p.polroles) and r.rolname='anon')
  )
""")
print("anon_or_public_write_policies", c.fetchall())
conn.close()
