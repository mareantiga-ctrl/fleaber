import importlib.util
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
TAG = "TESTE-C3-243-B"
spec = importlib.util.spec_from_file_location("z", ROOT / "tool/run_zip144_2_stripe_e2e_prod.py")
z = importlib.util.module_from_spec(spec)
spec.loader.exec_module(z)
z.load_env()
conn, Cur = z.pg()
cur = conn.cursor(cursor_factory=Cur)
cur.execute("select count(*) as n from public.products where title like %s", (f"{TAG}%",))
print("leftover_products", cur.fetchone()["n"])
cur.execute(
    "select count(*) as n from public.orders where delivery_point_ref like %s",
    (f"PUDO-{TAG}%",),
)
print("leftover_orders_pudo", cur.fetchone()["n"])
cur.execute(
    """
    select id::text, status, amount_paid_cents, shipping_modality, dpd_service
    from public.orders where id='d896fe22-d7f8-45ca-b2d8-a8bb494af541'::uuid
    """
)
print("baseline", dict(cur.fetchone() or {}))
conn.close()
