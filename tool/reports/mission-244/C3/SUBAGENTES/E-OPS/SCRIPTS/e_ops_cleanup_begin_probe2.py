"""Cleanup both begin probe attempts/orders with valid statuses."""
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

cur.execute(
    """
    select pg_get_constraintdef(oid) as def
    from pg_constraint
    where conrelid='public.commerce_checkout_attempts'::regclass
      and conname='commerce_checkout_attempts_status_check'
    """
)
status_chk = cur.fetchone()["def"]

pairs = [
    ("4f8696be-e773-4530-9c3b-b73ebc140dcb", "9e6dde59-0b38-45e5-976b-18e7cb7ae8d9"),
    ("d30efb81-d6bf-49a7-aff2-21acafd29a1c", "6675c51e-5761-489c-b899-eddc2de94d43"),
]
# prefer timed_out if allowed
allowed = status_chk
target_status = "timed_out" if "timed_out" in allowed else "abandoned"
if "abandoned" in allowed and "timed_out" not in allowed:
    target_status = "abandoned"

results = {"status_check": status_chk, "target_status": target_status, "rows": []}
cur.execute("select set_config('batata.allow_internal_order_cols', '1', false)")
for aid, oid in pairs:
    before = {}
    cur.execute(
        "select id::text, status from public.commerce_checkout_attempts where id=%s::uuid",
        (aid,),
    )
    before["attempt"] = dict(cur.fetchone() or {})
    cur.execute(
        "select id::text, status from public.orders where id=%s::uuid", (oid,)
    )
    before["order"] = dict(cur.fetchone() or {})
    cur.execute(
        """
        update public.commerce_checkout_holds
        set status='released', released_at=timezone('utc', now())
        where attempt_id=%s::uuid and status='active'
        """,
        (aid,),
    )
    cur.execute(
        """
        update public.commerce_checkout_attempts
        set status=%s, updated_at=timezone('utc', now())
        where id=%s::uuid
          and lower(trim(coalesce(status,''))) not in ('payment_succeeded')
        """,
        (target_status, aid),
    )
    cur.execute(
        """
        update public.orders
        set status='cancelado', expiry_reason='c3_243_e_ops_probe_cleanup'
        where id=%s::uuid
          and lower(trim(coalesce(status,''))) not in ('pago','enviado','entregue','reembolsado')
        """,
        (oid,),
    )
    after = {}
    cur.execute(
        "select id::text, status from public.commerce_checkout_attempts where id=%s::uuid",
        (aid,),
    )
    after["attempt"] = dict(cur.fetchone() or {})
    cur.execute(
        "select id::text, status, expiry_reason from public.orders where id=%s::uuid",
        (oid,),
    )
    after["order"] = dict(cur.fetchone() or {})
    cur.execute(
        "select count(*)::int as n from public.commerce_checkout_holds where attempt_id=%s::uuid and status='active'",
        (aid,),
    )
    after["active_holds"] = cur.fetchone()["n"]
    results["rows"].append({"attempt_id": aid, "order_id": oid, "before": before, "after": after})

(OUT / "14_begin_probe_cleanup.json").write_text(
    json.dumps(results, indent=2, ensure_ascii=False, default=str), encoding="utf-8"
)
print(json.dumps(results, indent=2, default=str))
conn.close()
