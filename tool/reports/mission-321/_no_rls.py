import sys, json
from pathlib import Path
from datetime import datetime, timezone
ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect
conn, w = connect()
c = conn.cursor()
c.execute("""
select c.relname,
  has_table_privilege('anon', c.oid, 'SELECT') as anon_sel,
  has_table_privilege('anon', c.oid, 'INSERT') as anon_ins,
  has_table_privilege('authenticated', c.oid, 'SELECT') as auth_sel,
  has_table_privilege('authenticated', c.oid, 'INSERT') as auth_ins,
  has_table_privilege('authenticated', c.oid, 'UPDATE') as auth_upd,
  has_table_privilege('authenticated', c.oid, 'DELETE') as auth_del
from pg_class c
join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public' and c.relkind='r' and not c.relrowsecurity
order by 1
""")
rows=[{"table":a,"anon_sel":b,"anon_ins":c2,"auth_sel":d,"auth_ins":e,"auth_upd":f,"auth_del":g}
      for a,b,c2,d,e,f,g in c.fetchall()]
# prioritize those with any client grants
risky=[r for r in rows if r["anon_sel"] or r["anon_ins"] or r["auth_ins"] or r["auth_upd"] or r["auth_del"]]
out={"where":w,"ts":datetime.now(timezone.utc).isoformat(),"no_rls_n":len(rows),"risky_client_grants":risky,"all_no_rls":[r["table"] for r in rows]}
Path("tool/reports/mission-321/provas/bd_tables_no_rls_321.json").write_text(json.dumps(out,indent=2),encoding="utf-8")
print("no_rls", len(rows), "risky", len(risky))
for r in risky[:40]:
  print(r)
conn.close()
