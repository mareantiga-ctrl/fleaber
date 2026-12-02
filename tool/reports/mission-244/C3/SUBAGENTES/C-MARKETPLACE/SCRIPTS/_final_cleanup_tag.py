"""Sweep leftover TESTE-C3-243-C rows after audit runs."""
import importlib.util
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
TAG = "TESTE-C3-243-C"
spec = importlib.util.spec_from_file_location("z", ROOT / "tool/run_zip144_2_stripe_e2e_prod.py")
z = importlib.util.module_from_spec(spec)
spec.loader.exec_module(z)
z.load_env()
conn, Cur = z.pg()
cur = conn.cursor(cursor_factory=Cur)
z.as_postgres(cur)
cur.execute(
    """
    update public.commerce_checkout_holds h
    set status='released', released_at=timezone('utc', now())
    from public.products p
    where h.product_id=p.id and p.description=%s and h.status='active'
    """,
    (TAG,),
)
print("holds_released", cur.rowcount)
cur.execute(
    """
    update public.orders o set status='cancelado'
    from public.products p
    where o.product_id=p.id and p.description=%s
      and lower(trim(coalesce(o.status,''))) not in
        ('pago','enviado','concluido','entregue','cancelado')
    """,
    (TAG,),
)
print("orders_cancelled", cur.rowcount)
cur.execute(
    """
    update public.commerce_checkout_attempts a
    set status='timed_out', updated_at=timezone('utc', now())
    from public.orders o
    join public.products p on p.id=o.product_id
    where a.id=o.checkout_attempt_id and p.description=%s
      and a.status is distinct from 'payment_succeeded'
    """,
    (TAG,),
)
print("attempts_timeout", cur.rowcount)
cur.execute(
    """
    update public.product_bundles b
    set status='cancelled'
    where exists (
      select 1 from public.products p
      where p.id = any(b.product_ids) and p.description=%s
    ) and b.status in ('pending','awaiting_payment','quoted')
    """,
    (TAG,),
)
print("bundles_cancelled", cur.rowcount)
cur.execute(
    """
    update public.products
    set list_on_marketplace=false, is_draft=true, is_sold=true
    where description=%s or title like %s
    """,
    (TAG, f"{TAG}%"),
)
print("products_delisted", cur.rowcount)
cur.execute(
    """
    select count(*) as n from public.products
    where description=%s and list_on_marketplace=true
    """,
    (TAG,),
)
print("still_listed", cur.fetchone()["n"])
conn.close()
