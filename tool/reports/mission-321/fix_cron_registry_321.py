#!/usr/bin/env python3
"""LM-01370 — clean stale aliases in batata_cron_install_status."""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\cron_registry_fix_321.json"
)


def main() -> int:
    conn, where = connect()
    out = {"where": where, "steps": []}
    with conn.cursor() as cur:
        cur.execute(
            """
            select column_name from information_schema.columns
            where table_schema='public' and table_name='batata_cron_install_status'
            order by ordinal_position
            """
        )
        cols = [r[0] for r in cur.fetchall()]
        out["cols"] = cols
        cur.execute("select * from public.batata_cron_install_status")
        names = [d[0] for d in cur.description]
        rows = []
        for r in cur.fetchall():
            rows.append({names[i]: (str(r[i])[:200] if r[i] is not None else None) for i in range(len(names))})
        out["before"] = rows

        # Heuristic: rows whose function_name / job_name / alias doesn't exist as pg_proc or cron.job
        name_cols = [c for c in cols if c in ("function_name", "fn_name", "job_name", "alias", "name", "cron_name")]
        out["name_cols"] = name_cols

        stale_ids = []
        for row in rows:
            candidates = []
            for c in name_cols:
                if row.get(c):
                    candidates.append(row[c])
            # also scan all string fields for public.fn(
            for v in row.values():
                if v and "public." in v:
                    candidates.extend(re.findall(r"public\.([a-zA-Z0-9_]+)", v))
            missing = []
            for fn in candidates:
                cur.execute(
                    """
                    select exists(
                      select 1 from pg_proc p
                      join pg_namespace n on n.oid=p.pronamespace
                      where n.nspname='public' and p.proname=%s
                    )
                    or exists(select 1 from cron.job where jobname=%s)
                    """,
                    (fn, fn),
                )
                if not cur.fetchone()[0]:
                    missing.append(fn)
            if missing:
                pk = row.get("id") or row.get("job_name") or row.get("function_name")
                stale_ids.append({"pk": pk, "missing": missing, "row": row})

        out["stale"] = stale_ids

        if stale_ids and "id" in cols:
            ids = [s["pk"] for s in stale_ids if s["pk"]]
            cur.execute(
                "delete from public.batata_cron_install_status where id = any(%s::uuid[])",
                (ids,),
            )
            out["steps"].append(f"deleted_stale_by_id={cur.rowcount}")
            conn.commit()
        elif stale_ids and "job_name" in cols:
            names_del = [s["pk"] for s in stale_ids if s["pk"]]
            cur.execute(
                "delete from public.batata_cron_install_status where job_name = any(%s::text[])",
                (names_del,),
            )
            out["steps"].append(f"deleted_stale_by_job_name={cur.rowcount}")
            conn.commit()
        else:
            out["steps"].append("no_stale_or_no_pk_delete")

        cur.execute("select count(*)::int from public.batata_cron_install_status")
        out["after_count"] = cur.fetchone()[0]
    conn.close()
    OUT.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
    print(json.dumps(out, indent=2, default=str)[:5000])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
