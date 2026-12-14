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
    delete from public.batata_cron_install_status
     where job_name in (
       'batata_invoke_reconcile_stale_checkouts',
       'batata_invoke_reconcile_pending_payouts'
     )
     and coalesce(verify_ok, false) = false
    """
)
deleted = cur.rowcount
conn.commit()
cur.execute(
    "select job_name, verify_ok, cron_jobid from public.batata_cron_install_status order by 1"
)
rows = [{"job": r[0], "ok": r[1], "id": r[2]} for r in cur.fetchall()]
conn.close()
print(json.dumps({"where": where, "deleted": deleted, "rows": rows}, indent=2))
