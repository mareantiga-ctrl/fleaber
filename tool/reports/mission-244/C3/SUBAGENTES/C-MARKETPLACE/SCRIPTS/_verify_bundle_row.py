import importlib.util
import json
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
spec = importlib.util.spec_from_file_location("z", ROOT / "tool/run_zip144_2_stripe_e2e_prod.py")
z = importlib.util.module_from_spec(spec)
spec.loader.exec_module(z)
z.load_env()
conn, Cur = z.pg()
cur = conn.cursor(cursor_factory=Cur)
bid = "2cd32d05-f3a9-4421-9dd2-b472bea06a0e"
cur.execute(
    """
    select id::text, status, articles_cents, shipping_cents, protection_cents,
           grand_total_cents, quote_fingerprint, quote_shipping_modality,
           quote_delivery_point_ref
    from public.product_bundles where id=%s::uuid
    """,
    (bid,),
)
print(json.dumps(dict(cur.fetchone() or {}), default=str, indent=2))
# Does confirm_quote set GUC?
cur.execute(
    """
    select pg_get_functiondef(p.oid) as def
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='batata_bundle_seller_confirm_quote'
    """
)
d = (cur.fetchone() or {}).get("def") or ""
print("sets_commerce_confirm", "batata.commerce_confirm" in d)
print("sets_allow_internal", "batata.allow_internal" in d)
conn.close()
