import sys, json
from pathlib import Path
from datetime import datetime, timezone
ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect
conn, w = connect()
c = conn.cursor()
# Functions used as triggers that anon can still EXECUTE
c.execute("""
select distinct
  n.nspname||'.'||p.proname||'('||pg_get_function_identity_arguments(p.oid)||')' as sig,
  p.proname
from pg_trigger t
join pg_proc p on p.oid = t.tgfoid
join pg_namespace n on n.oid = p.pronamespace
where not t.tgisinternal
  and n.nspname = 'public'
  and has_function_privilege('anon', p.oid, 'EXECUTE')
order by 1
""")
trig = [{"sig": a, "name": b} for a,b in c.fetchall()]
print("trigger_fns_anon_exec", len(trig))
for t in trig:
  print(" ", t["sig"])
Path("tool/reports/mission-321/provas/bd_anon_trigger_exec_321.json").write_text(
  json.dumps({"where": w, "ts": datetime.now(timezone.utc).isoformat(), "fns": trig}, indent=2),
  encoding="utf-8")
conn.close()
