"""Cleanup orders/holds/attempt left by E05 begin proof."""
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

attempt = "4f8696be-e773-4530-9c3b-b73ebc140dcb"
order = "9e6dde59-0b38-45e5-976b-18e7cb7ae8d9"
before = {}
cur.execute(
    "select id::text, status from public.commerce_checkout_attempts where id=%s::uuid",
    (attempt,),
)
before["attempt"] = dict(cur.fetchone() or {})
cur.execute(
    "select id::text, status from public.orders where id=%s::uuid",
    (order,),
)
before["order"] = dict(cur.fetchone() or {})
cur.execute(
    "select count(*)::int as n from public.commerce_checkout_holds where attempt_id=%s::uuid and status='active'",
    (attempt,),
)
before["active_holds"] = cur.fetchone()["n"]

cur.execute(
    """
    update public.commerce_checkout_holds
    set status='released', released_at=timezone('utc', now())
    where attempt_id=%s::uuid and status='active'
    """,
    (attempt,),
)
cur.execute(
    """
    update public.commerce_checkout_attempts
    set status='cancelled', updated_at=timezone('utc', now())
    where id=%s::uuid
      and lower(trim(coalesce(status,''))) not in ('payment_succeeded')
    """,
    (attempt,),
)
cur.execute("select set_config('batata.allow_internal_order_cols', '1', false)")
cur.execute(
    """
    update public.orders
    set status='cancelado', expiry_reason='c3_243_e_ops_probe_cleanup'
    where id=%s::uuid
      and lower(trim(coalesce(status,''))) not in ('pago','enviado','entregue','reembolsado')
    """,
    (order,),
)
after = {}
cur.execute(
    "select id::text, status from public.commerce_checkout_attempts where id=%s::uuid",
    (attempt,),
)
after["attempt"] = dict(cur.fetchone() or {})
cur.execute(
    "select id::text, status, expiry_reason from public.orders where id=%s::uuid",
    (order,),
)
after["order"] = dict(cur.fetchone() or {})
cur.execute(
    "select count(*)::int as n from public.commerce_checkout_holds where attempt_id=%s::uuid and status='active'",
    (attempt,),
)
after["active_holds"] = cur.fetchone()["n"]

payload = {"before": before, "after": after}
(OUT / "14_begin_probe_cleanup.json").write_text(
    json.dumps(payload, indent=2, ensure_ascii=False, default=str), encoding="utf-8"
)
print(json.dumps(payload, indent=2, default=str))
conn.close()
