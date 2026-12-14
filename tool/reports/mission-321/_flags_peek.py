import sys, json
from pathlib import Path
from datetime import datetime, timezone
ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect
conn, w = connect()
c = conn.cursor()
out = {"where": w, "ts": datetime.now(timezone.utc).isoformat()}
for table, keycol, valcol in [
  ("fleaber_feature_flags", "key", "value"),
  ("batata_uc_feature_flags", "key", "enabled"),
]:
  c.execute(
    f"""
    select column_name from information_schema.columns
    where table_schema='public' and table_name=%s
    """,
    (table,),
  )
  cols = [r[0] for r in c.fetchall()]
  out[f"{table}_cols"] = cols
  if not cols:
    continue
  # pick likely columns
  c.execute(f"select * from public.{table} limit 5")
  names = [d[0] for d in c.description]
  rows = c.fetchall()
  out[table] = [dict(zip(names, [str(x)[:60] if x is not None else None for x in r])) for r in rows]
print(json.dumps(out, indent=2)[:4000])
Path("tool/reports/mission-321/provas/bd_feature_flags_321.json").write_text(json.dumps(out, indent=2), encoding="utf-8")
conn.close()
