import sys
from pathlib import Path
ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect
conn, w = connect()
c = conn.cursor()
c.execute("""
select n.nspname, p.proname, pg_get_function_identity_arguments(p.oid)
from pg_proc p join pg_namespace n on n.oid=p.pronamespace
where p.proname ilike '%auto_feedback%' or p.proname ilike '%batata_generate%'
""")
print(c.fetchall())
conn.close()
