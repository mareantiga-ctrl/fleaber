#!/usr/bin/env python3
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\anonymize_fn_live_321.sql"
)
conn, _ = connect()
cur = conn.cursor()
cur.execute(
    """
    select pg_get_functiondef(p.oid)
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='batata_anonymize_account_for_deletion'
    limit 1
    """
)
body = cur.fetchone()[0]
OUT.write_text(body, encoding="utf-8")
print("len", len(body))
for i, ln in enumerate(body.splitlines(), 1):
    if any(k in ln.lower() for k in ("email", "auth.users", "ban", "anonym", "placeholder", "deleted")):
        print(f"{i:04d}|{ln}")
conn.close()
