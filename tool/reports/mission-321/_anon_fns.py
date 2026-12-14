import sys, json
from pathlib import Path
from datetime import datetime, timezone
ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect
conn, w = connect()
c = conn.cursor()
# SECURITY DEFINER functions executable by anon
c.execute("""
select n.nspname||'.'||p.proname||'('||pg_get_function_identity_arguments(p.oid)||')' as sig,
  p.prosecdef as security_definer
from pg_proc p
join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public'
  and has_function_privilege('anon', p.oid, 'EXECUTE')
  and p.prosecdef = true
order by 1
""")
secdef = [r[0] for r in c.fetchall()]
# All anon-executable functions that look write/admin
c.execute("""
select n.nspname||'.'||p.proname||'('||pg_get_function_identity_arguments(p.oid)||')' as sig
from pg_proc p
join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public'
  and has_function_privilege('anon', p.oid, 'EXECUTE')
  and (
    p.proname ilike '%admin%'
    or p.proname ilike '%refund%'
    or p.proname ilike '%wallet%'
    or p.proname ilike '%expire%'
    or p.proname ilike '%settle%'
    or p.proname ilike '%delete%'
    or p.proname ilike '%grant%'
    or p.proname ilike '%nuke%'
    or p.proname ilike '%truncate%'
    or p.proname ilike '%service%'
    or p.proname ilike '%batata_%'
  )
order by 1
""")
suspicious = [r[0] for r in c.fetchall()]
out={"where":w,"ts":datetime.now(timezone.utc).isoformat(),"anon_secdef_n":len(secdef),"anon_secdef":secdef[:80],"anon_suspicious_n":len(suspicious),"anon_suspicious":suspicious[:100]}
Path("tool/reports/mission-321/provas/bd_anon_exec_fns_321.json").write_text(json.dumps(out,indent=2),encoding="utf-8")
print("secdef", len(secdef))
for s in secdef[:40]: print(" ", s)
print("suspicious", len(suspicious))
for s in suspicious[:40]: print(" ", s)
conn.close()
