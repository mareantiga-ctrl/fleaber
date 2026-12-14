import sys, json
from pathlib import Path
from datetime import datetime, timezone
ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect
MIG = ROOT / "supabase/migrations/20261214113000_c1_321_revoke_anon_dml_live_ps_batch_batata.sql"
OUT = ROOT / "tool/reports/mission-321/provas/rt_revoke_anon_dml_batch3_321.json"
conn, w = connect()
c = conn.cursor()
before = c.execute  # noop placemark
c.execute(MIG.read_text(encoding="utf-8"))
c.execute("""
select c.relname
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
left = [r[0] for r in c.fetchall()]
out = {
  "where": w,
  "ts": datetime.now(timezone.utc).isoformat(),
  "migration": MIG.name,
  "applied": True,
  "anon_dml_remaining": left,
  "result": "PASS" if len(left)==0 else "PARTIAL",
}
OUT.write_text(json.dumps(out, indent=2), encoding="utf-8")
print(json.dumps(out, indent=2))
conn.close()
