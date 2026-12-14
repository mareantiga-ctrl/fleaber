#!/usr/bin/env python3
"""LM-01370 — cron install registry stale function-named aliases."""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\cron_registry_321.json"
)


def main() -> int:
    conn, where = connect()
    out = {"where": where}
    with conn.cursor() as cur:
        cur.execute(
            """
            select tablename from pg_tables
            where schemaname='public'
              and (tablename ilike '%cron%' or tablename ilike '%install%registry%')
            order by 1
            """
        )
        out["tables"] = [r[0] for r in cur.fetchall()]
        for t in out["tables"]:
            cur.execute(f"select * from public.{t} limit 30")
            cols = [d[0] for d in cur.description]
            rows = []
            for r in cur.fetchall():
                rows.append({cols[i]: str(r[i])[:120] if r[i] is not None else None for i in range(len(cols))})
            out[t] = {"cols": cols, "rows": rows}

        cur.execute(
            """
            select jobid, jobname, schedule, command, active
            from cron.job
            order by jobid
            """
        )
        out["cron_jobs"] = [
            {
                "id": r[0],
                "name": r[1],
                "sched": r[2],
                "cmd": (r[3] or "")[:200],
                "active": r[4],
            }
            for r in cur.fetchall()
        ]
        # Detect commands calling missing functions
        stale = []
        for j in out["cron_jobs"]:
            cmd = j["cmd"]
            # extract public.fn_name(
            import re

            for m in re.finditer(r"public\.([a-zA-Z0-9_]+)\s*\(", cmd):
                fn = m.group(1)
                cur.execute(
                    """
                    select exists(
                      select 1 from pg_proc p
                      join pg_namespace n on n.oid=p.pronamespace
                      where n.nspname='public' and p.proname=%s
                    )
                    """,
                    (fn,),
                )
                exists = cur.fetchone()[0]
                if not exists:
                    stale.append({"job": j["name"], "missing_fn": fn, "cmd": cmd})
        out["stale_missing_fns"] = stale
    conn.close()
    OUT.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
    print(json.dumps({k: out[k] for k in ("where", "tables", "stale_missing_fns", "cron_jobs")}, indent=2, default=str)[:5000])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
