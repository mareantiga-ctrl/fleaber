import importlib.util
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
spec = importlib.util.spec_from_file_location("z", ROOT / "tool/run_zip144_2_stripe_e2e_prod.py")
z = importlib.util.module_from_spec(spec)
spec.loader.exec_module(z)
z.load_env()
conn, Cur = z.pg()
cur = conn.cursor(cursor_factory=Cur)
for name in (
    "batata_commerce_checkout_begin",
    "batata_commerce_quote_shipping_cents",
    "batata_finalize_stripe_order_refund",
    "batata_wallet_payout_finish",
):
    cur.execute(
        """
        select pg_get_function_identity_arguments(p.oid) as args
        from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and p.proname=%s
        """,
        (name,),
    )
    print(name, [r["args"] for r in cur.fetchall()])
