import sys, json
from pathlib import Path
from datetime import datetime, timezone
ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect
conn, w = connect()
c = conn.cursor()
out = {"where": w, "ts": datetime.now(timezone.utc).isoformat()}

# Oversell uniqueness / constraints around holds
c.execute("""
select conname, pg_get_constraintdef(oid)
from pg_constraint
where conrelid = 'public.commerce_checkout_holds'::regclass
order by 1
""")
out["holds_constraints"] = [{"name": a, "def": b} for a,b in c.fetchall()]

c.execute("""
select indexname, indexdef from pg_indexes
where schemaname='public' and tablename='commerce_checkout_holds'
""")
out["holds_indexes"] = [{"name": a, "def": b} for a,b in c.fetchall()]

# Anon privileges on critical tables — truncate?
for t in ("products","orders","chats","chat_messages","commerce_checkout_attempts","commerce_checkout_holds"):
  c.execute("""
  select
    has_table_privilege('anon', %s::regclass, 'SELECT'),
    has_table_privilege('anon', %s::regclass, 'INSERT'),
    has_table_privilege('anon', %s::regclass, 'UPDATE'),
    has_table_privilege('anon', %s::regclass, 'DELETE'),
    has_table_privilege('anon', %s::regclass, 'TRUNCATE')
  """, (f"public.{t}",)*5)
  s,i,u,d,tr = c.fetchone()
  c.execute("""
  select c.relrowsecurity, c.relforcerowsecurity
  from pg_class c join pg_namespace n on n.oid=c.relnamespace
  where n.nspname='public' and c.relname=%s
  """, (t,))
  r = c.fetchone()
  out[f"priv_{t}"] = {
    "select": bool(s), "insert": bool(i), "update": bool(u), "delete": bool(d),
    "truncate": bool(tr),
    "rls": bool(r[0]) if r else None, "force_rls": bool(r[1]) if r else None,
  }

Path("tool/reports/mission-321/provas/bd_grants_oversell_321.json").write_text(json.dumps(out, indent=2), encoding="utf-8")
print(json.dumps(out, indent=2)[:5000])
conn.close()
