import sys, json
from pathlib import Path
from datetime import datetime, timezone
ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect
conn, w = connect()
c = conn.cursor()
# Remaining anon-exec SECURITY DEFINER (not already revoked)
c.execute("""
select n.nspname||'.'||p.proname||'('||pg_get_function_identity_arguments(p.oid)||')' as sig,
  p.proname,
  exists (
    select 1 from pg_trigger t where t.tgfoid=p.oid and not t.tgisinternal
  ) as is_trigger
from pg_proc p
join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public'
  and p.prosecdef
  and has_function_privilege('anon', p.oid, 'EXECUTE')
order by 1
""")
rows=[{"sig":a,"name":b,"is_trigger":c2} for a,b,c2 in c.fetchall()]
print("remaining_anon_secdef", len(rows))
for r in rows:
  print(("TRIG " if r["is_trigger"] else "RPC  "), r["sig"])
Path("tool/reports/mission-321/provas/bd_anon_secdef_remaining_321.json").write_text(
  json.dumps({"where":w,"ts":datetime.now(timezone.utc).isoformat(),"fns":rows},indent=2), encoding="utf-8")
conn.close()
