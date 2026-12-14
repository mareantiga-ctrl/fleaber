import sys, json
from pathlib import Path
from datetime import datetime, timezone
ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect
MIG = ROOT / "supabase/migrations/20261214115000_c1_321_revoke_anon_trigger_exec_batata.sql"
OUT = ROOT / "tool/reports/mission-321/provas/rt_revoke_trigger_exec_321.json"
conn, w = connect()
c = conn.cursor()
c.execute(MIG.read_text(encoding="utf-8"))
c.execute("""
select count(*) from pg_trigger t
join pg_proc p on p.oid=t.tgfoid
join pg_namespace n on n.oid=p.pronamespace
where not t.tgisinternal and n.nspname='public'
  and has_function_privilege('anon', p.oid, 'EXECUTE')
""")
left = int(c.fetchone()[0])
c.execute("select has_function_privilege('anon', 'public.batata_is_admin()', 'EXECUTE')")
admin = bool(c.fetchone()[0])
# smoke: guest session still callable
c.execute("select has_function_privilege('anon', 'public.batata_commerce_guest_session_create(integer)', 'EXECUTE')")
guest = bool(c.fetchone()[0])
out={"where":w,"ts":datetime.now(timezone.utc).isoformat(),"migration":MIG.name,
     "anon_trigger_exec_left":left,"anon_is_admin":admin,"anon_guest_create":guest,
     "result":"PASS" if left==0 and not admin and guest else "FAIL"}
OUT.write_text(json.dumps(out,indent=2),encoding="utf-8")
print(json.dumps(out,indent=2))
conn.close()
