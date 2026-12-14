import sys, json
from pathlib import Path
from datetime import datetime, timezone
ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect
conn, w = connect()
c = conn.cursor()
# Critical tables with anon write grants still
c.execute("""
select c.relname,
  has_table_privilege('anon', c.oid, 'INSERT') as ins,
  has_table_privilege('anon', c.oid, 'UPDATE') as upd,
  has_table_privilege('anon', c.oid, 'DELETE') as del,
  c.relrowsecurity as rls,
  c.relforcerowsecurity as force
from pg_class c
join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public' and c.relkind='r'
  and (
    has_table_privilege('anon', c.oid, 'INSERT')
    or has_table_privilege('anon', c.oid, 'UPDATE')
    or has_table_privilege('anon', c.oid, 'DELETE')
  )
order by 1
""")
rows=[{"table":a,"insert":b,"update":c2,"delete":d,"rls":e,"force":f} for a,b,c2,d,e,f in c.fetchall()]
print("anon_dml_tables", len(rows))
for r in rows[:60]:
  print(r)
Path("tool/reports/mission-321/provas/bd_anon_dml_remaining_321.json").write_text(
  json.dumps({"where":w,"ts":datetime.now(timezone.utc).isoformat(),"tables":rows}, indent=2), encoding="utf-8")
conn.close()
