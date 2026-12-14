#!/usr/bin/env python3
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

conn, _ = connect()
with conn.cursor() as cur:
    cur.execute(
        """
        select polname, polcmd, pg_get_expr(polqual, polrelid), pg_get_expr(polwithcheck, polrelid),
               polroles::regrole[]
        from pg_policy
        where polrelid = 'public.profiles'::regclass
        order by 1
        """
    )
    for r in cur.fetchall():
        print("---", r[0], "cmd", r[1])
        print(" using:", r[2])
        print(" check:", r[3])
        print(" roles:", r[4])
conn.close()
