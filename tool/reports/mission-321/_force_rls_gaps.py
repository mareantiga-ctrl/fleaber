import sys, json
from pathlib import Path
from datetime import datetime, timezone
ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect
conn, w = connect()
c = conn.cursor()
c.execute("""
select c.relname
from pg_class c
join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public' and c.relkind='r'
  and c.relrowsecurity = true
  and c.relforcerowsecurity = false
order by 1
""")
missing = [r[0] for r in c.fetchall()]
c.execute("""
select count(*) from pg_class c
join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public' and c.relkind='r' and c.relrowsecurity and c.relforcerowsecurity
""")
forced = int(c.fetchone()[0])
print(json.dumps({"where": w, "force_on": forced, "rls_on_force_off": missing, "n_missing": len(missing)}, indent=2))
Path("tool/reports/mission-321/provas/bd_force_rls_gaps_321.json").write_text(
  json.dumps({"where": w, "ts": datetime.now(timezone.utc).isoformat(), "missing_force": missing}, indent=2),
  encoding="utf-8")
conn.close()
