import sys, json
from pathlib import Path
from datetime import datetime, timezone
ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect
conn, w = connect()
c = conn.cursor()
out = {"where": w, "ts": datetime.now(timezone.utc).isoformat()}
c.execute("""
select count(*) filter (where processed_at is null) as pending,
       count(*) filter (where processed_at is null and locked_at is not null) as locked,
       count(*) filter (where processed_at is null and next_retry_at < now()) as due
from public.commerce_checkout_expire_queue
""")
r = c.fetchone()
out["expire_queue"] = {"pending": int(r[0]), "locked": int(r[1]), "due": int(r[2])}
c.execute("""
select status, count(*) from public.commerce_checkout_attempts
where created_at > now() - interval '14 days'
group by 1 order by 2 desc
""")
out["attempts_14d"] = [{"status": a, "n": int(b)} for a,b in c.fetchall()]
c.execute("""
select status, count(*) from public.commerce_checkout_holds
where created_at > now() - interval '14 days'
group by 1 order by 2 desc
""")
out["holds_14d"] = [{"status": a, "n": int(b)} for a,b in c.fetchall()]
c.execute("""
select count(*) from public.commerce_checkout_holds
where status='held' and released_at is null and expires_at < now()
""")
out["held_past_expiry"] = int(c.fetchone()[0])
c.execute("""
select tablename from pg_tables where schemaname='public'
and (tablename ilike '%ops%' or tablename ilike '%flag%' or tablename ilike '%config%')
order by 1 limit 30
""")
out["config_tables"] = [r[0] for r in c.fetchall()]
print(json.dumps(out, indent=2))
Path(r"tool/reports/mission-321/provas/bd_commerce_health_321.json").write_text(json.dumps(out, indent=2), encoding="utf-8")
conn.close()
