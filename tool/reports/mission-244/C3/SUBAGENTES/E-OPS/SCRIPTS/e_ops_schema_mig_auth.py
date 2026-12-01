"""Document auth.schema_migrations shape (no name col) for E04 aviso."""
from __future__ import annotations

import importlib.util
import json
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports"
    r"\243-C3-auditoria-independente\SUBAGENTES\E-OPS\PROVAS"
)
spec = importlib.util.spec_from_file_location(
    "z1442", ROOT / "tool/run_zip144_2_stripe_e2e_prod.py"
)
z = importlib.util.module_from_spec(spec)
spec.loader.exec_module(z)
z.load_env()
conn, Cur = z.pg()
cur = conn.cursor(cursor_factory=Cur)
out = {}
cur.execute(
    """
    select column_name, data_type
    from information_schema.columns
    where table_schema='auth' and table_name='schema_migrations'
    order by ordinal_position
    """
)
out["auth_schema_migrations_cols"] = [dict(r) for r in cur.fetchall()]
try:
    cur.execute("select version from auth.schema_migrations order by version::text desc limit 20")
    out["auth_versions_sample"] = [r["version"] for r in cur.fetchall()]
except Exception as e:
    conn.rollback()
    out["auth_versions_err"] = str(e)[:300]
try:
    cur.execute(
        """
        select version::text as version
        from auth.schema_migrations
        where version::text like '%%93300%%'
           or version::text like '%%93400%%'
           or version::text like '%%93500%%'
           or version::text like '%%93600%%'
           or version::text like '20261112093%%'
        """
    )
    out["auth_claimed_hits"] = [r["version"] for r in cur.fetchall()]
except Exception as e:
    conn.rollback()
    out["auth_claimed_err"] = str(e)[:300]

(OUT / "13_auth_schema_migrations.json").write_text(
    json.dumps(out, indent=2, ensure_ascii=False, default=str), encoding="utf-8"
)
print(json.dumps(out, indent=2, default=str)[:2000])
conn.close()
