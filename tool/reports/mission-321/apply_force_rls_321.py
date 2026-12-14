import sys, json
from pathlib import Path
from datetime import datetime, timezone
ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect
MIG = ROOT / "supabase/migrations/20261214114000_c1_321_force_rls_remaining_public_batata.sql"
OUT = ROOT / "tool/reports/mission-321/provas/rt_force_rls_remaining_321.json"
conn, w = connect()
c = conn.cursor()
c.execute("""
select count(*) from pg_class c
join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public' and c.relkind='r'
  and c.relrowsecurity and not c.relforcerowsecurity
""")
before = int(c.fetchone()[0])
c.execute(MIG.read_text(encoding="utf-8"))
c.execute("""
select count(*) from pg_class c
join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public' and c.relkind='r'
  and c.relrowsecurity and not c.relforcerowsecurity
""")
after = int(c.fetchone()[0])
c.execute("""
select count(*) from pg_class c
join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public' and c.relkind='r'
  and c.relrowsecurity and c.relforcerowsecurity
""")
forced = int(c.fetchone()[0])
# smoke: anon select favorites should still work or be empty via RLS
c.execute("begin")
c.execute("set local role anon")
try:
  c.execute("select count(*) from public.favorites")
  fav = int(c.fetchone()[0])
  anon_fav = fav
except Exception as e:
  anon_fav = f"err:{type(e).__name__}:{e}"
c.execute("rollback")
out = {
  "where": w,
  "ts": datetime.now(timezone.utc).isoformat(),
  "migration": MIG.name,
  "missing_force_before": before,
  "missing_force_after": after,
  "force_on_count": forced,
  "anon_favorites_count": anon_fav,
  "result": "PASS" if after == 0 else "FAIL",
}
OUT.write_text(json.dumps(out, indent=2), encoding="utf-8")
print(json.dumps(out, indent=2))
conn.close()
