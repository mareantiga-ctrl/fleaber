"""Probe begin mão pós-93300 — cego (sem ler auditorias)."""
from __future__ import annotations

import importlib.util
import json
import uuid
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\243-C3-auditoria-independente\PROVAS")
TAG = "TESTE-C3-243-HAND"
spec = importlib.util.spec_from_file_location("z", ROOT / "tool/run_zip144_2_stripe_e2e_prod.py")
z = importlib.util.module_from_spec(spec)
spec.loader.exec_module(z)
z.load_env()

seller_id = z.os.environ["PROD_TEST_SELLER_ID"]
url = z.os.environ["SUPABASE_URL"].rstrip("/")
anon = z.os.environ["SUPABASE_ANON_KEY"]
buyer = z.auth_password(
    z.os.environ["PROD_TEST_BUYER_H1132_EMAIL"],
    z.os.environ["PROD_TEST_BUYER_H1132_PASSWORD"],
)
conn, Cur = z.pg()
cur = conn.cursor(cursor_factory=Cur)
pid = str(uuid.uuid4())
z.as_postgres(cur)
cur.execute(
    """
    insert into public.products (
      id, title, price, seller_id, quantity, is_draft, is_sold,
      shipping_weight_kg, shipping_weight_band, list_on_marketplace, description
    ) values (%s::uuid, %s, 5.00, %s::uuid, 2, false, false, 1.0, '0_3', true, %s)
    """,
    (pid, f"{TAG} item", seller_id, TAG),
)
conn.commit()
headers = {
    "apikey": anon,
    "Authorization": f"Bearer {buyer['access_token']}",
    "Content-Type": "application/json",
}
code, data = z.http(
    "POST",
    f"{url}/rest/v1/rpc/batata_commerce_checkout_begin",
    headers,
    {
        "p_lines": [{"product_id": pid, "quantity": 1}],
        "p_shipping_method": "mao",
        "p_payment_rail": "stripe",
        "p_delivery": {"shipping_modality": "hand_delivery"},
        "p_live_id": None,
        "p_client_idempotency_key": f"{TAG}-{uuid.uuid4()}",
        "p_confirm_remainder": False,
        "p_guest_token": None,
    },
)
# if ok, read dpd_service
detail = {}
if isinstance(data, dict) and data.get("ok") and data.get("order_ids"):
    oid = data["order_ids"][0]
    cur.execute(
        """
        select id::text, status, shipping_method, shipping_modality, dpd_service,
               amount_paid_cents
        from public.orders where id=%s::uuid
        """,
        (oid,),
    )
    detail["order"] = dict(cur.fetchone() or {})
    z.as_postgres(cur)
    cur.execute(
        "update public.orders set status='cancelado' where id=%s::uuid and lower(status) in ('payment_processing','reserva_pendente','aguarda_confirmacao')",
        (oid,),
    )
z.as_postgres(cur)
cur.execute(
    "update public.products set list_on_marketplace=false, is_draft=true where id=%s::uuid",
    (pid,),
)
conn.commit()
conn.close()
out = {"http": code, "body": data, "product_id": pid, "detail": detail}
(OUT / "hand_begin_probe_243.json").write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
print(json.dumps(out, indent=2, default=str)[:1200])
