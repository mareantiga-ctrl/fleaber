#!/usr/bin/env python3
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

conn, where = connect()
cur = conn.cursor()
cur.execute(
    """
    select tablename from pg_tables
    where schemaname='public'
      and (
        tablename ilike '%attempt%'
        or tablename ilike '%hold%'
        or tablename ilike '%checkout%'
        or tablename ilike '%expire%'
        or tablename ilike '%payment%'
      )
    order by 1
    """
)
tables = [r[0] for r in cur.fetchall()]
cur.execute(
    """
    select p.proname
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and (
        p.proname ilike '%expire%checkout%'
        or p.proname ilike '%checkout%expire%'
        or p.proname ilike '%gc%attempt%'
        or p.proname ilike '%hold%ttl%'
        or p.proname ilike '%zombie%'
      )
    order by 1
    """
)
fns = [r[0] for r in cur.fetchall()]
cur.execute(
    """
    select jobid, jobname, schedule, left(command, 180)
    from cron.job
    where command ilike '%expire%'
       or jobname ilike '%expire%'
       or command ilike '%hold%'
       or jobname ilike '%checkout%'
    order by jobid
    """
)
crons = [
    {"id": r[0], "name": r[1], "sched": r[2], "cmd": r[3]} for r in cur.fetchall()
]
conn.close()
print(json.dumps({"where": where, "tables": tables, "fns": fns, "crons": crons}, indent=2))
