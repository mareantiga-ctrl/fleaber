#!/usr/bin/env python3
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

conn, where = connect()
print("where", where)
with conn.cursor() as cur:
    cur.execute(
        """
        select pg_get_functiondef(p.oid), p.prosecdef
        from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and p.proname='batata_live_raffle_sync_product_qty'
        """
    )
    d = cur.fetchone()
    if not d:
        print("MISSING")
    else:
        print("secdef", d[1])
        print(d[0][:1500])
    for table in ("profiles", "orders", "hub_profiles_public"):
        cur.execute(
            """
            select grantee, privilege_type
            from information_schema.table_privileges
            where table_schema='public' and table_name=%s
              and grantee in ('anon','authenticated','PUBLIC')
            order by 1,2
            """,
            (table,),
        )
        print(table, "table", cur.fetchall())
conn.close()
