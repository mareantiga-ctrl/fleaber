#!/usr/bin/env python3
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import cred_pg
conn = cred_pg.connect(read_only=True)
rows = cred_pg.q(conn, """
select pg_get_functiondef(p.oid) def
from pg_proc p join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public' and p.proname='batata_live_item_stock'
  and pg_get_function_identity_arguments(p.oid)='p_live_item_id uuid'
""")
path = Path(__file__).resolve().parents[1] / "provas" / "A1_311_LIVE_ITEM_STOCK_BEFORE.sql"
path.write_text(rows[0]["def"], encoding="utf-8")
print(path, "lines", len(rows[0]["def"].splitlines()))
conn.close()
