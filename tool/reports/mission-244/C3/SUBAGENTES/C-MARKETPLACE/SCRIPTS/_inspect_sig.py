import importlib.util
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
spec = importlib.util.spec_from_file_location("z", ROOT / "tool/run_zip144_2_stripe_e2e_prod.py")
z = importlib.util.module_from_spec(spec)
spec.loader.exec_module(z)
z.load_env()
conn, Cur = z.pg()
cur = conn.cursor(cursor_factory=Cur)
cur.execute(
    """
    select column_name
    from information_schema.columns
    where table_schema='public' and table_name='commerce_checkout_holds'
    order by ordinal_position
    """
)
print("holds", [r["column_name"] for r in cur.fetchall()])
cur.execute(
    """
    select pg_get_function_identity_arguments(p.oid) as args
    from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='batata_bundle_seller_confirm_quote'
    """
)
print("confirm_quote", [r["args"] for r in cur.fetchall()])
conn.close()
