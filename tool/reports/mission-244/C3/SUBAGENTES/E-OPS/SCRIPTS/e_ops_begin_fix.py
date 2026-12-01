"""Re-prove buyer begin with required p_payment_rail; refine refund alive check."""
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
    select left(pg_get_functiondef(p.oid), 2500) as head
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname='public' and p.proname='batata_commerce_checkout_begin'
    limit 1
    """
)
head = cur.fetchone()["head"]

buyer = z.auth_password(
    z.os.environ["PROD_TEST_BUYER_H1132_EMAIL"],
    z.os.environ["PROD_TEST_BUYER_H1132_PASSWORD"],
)
seller = z.auth_password(
    z.os.environ["PROD_TEST_SELLER_EMAIL"],
    z.os.environ["PROD_TEST_SELLER_PASSWORD"],
)
url = z.os.environ["SUPABASE_URL"].rstrip("/")
anon = z.os.environ["SUPABASE_ANON_KEY"]
bh = {
    "apikey": anon,
    "Authorization": f"Bearer {buyer['access_token']}",
    "Content-Type": "application/json",
}
sh = {
    "apikey": anon,
    "Authorization": f"Bearer {seller['access_token']}",
    "Content-Type": "application/json",
}

cur.execute(
    """
    select id::text from public.products
    where coalesce(list_on_marketplace,false)=true
      and coalesce(is_draft,false)=false
      and coalesce(is_sold,false)=false
      and shipping_weight_kg is not null
      and quantity > 0
      and seller_id::text <> %s
    order by created_at desc nulls last
    limit 1
    """,
    (z.os.environ["PROD_TEST_BUYER_H1132_ID"],),
)
pid = cur.fetchone()["id"]

rails = ["stripe", "wallet", "card", "cpi", "payment_intent", "checkout"]
# also extract string literals near payment_rail from def
import re

literals = sorted(set(re.findall(r"'([a-z_]{3,40})'", head.lower())))
for lit in literals:
    if lit not in rails and any(x in lit for x in ("stripe", "wallet", "rail", "pay", "card")):
        rails.append(lit)

tries = {}
success = None
for rail in rails:
    body = {
        "p_lines": [{"product_id": pid, "quantity": 1}],
        "p_shipping_method": "mao",
        "p_payment_rail": rail,
        "p_delivery": {"shipping_modality": "hand_delivery"},
    }
    code, data = z.http(
        "POST", f"{url}/rest/v1/rpc/batata_commerce_checkout_begin", bh, body
    )
    entry = {"http": code, "body": data}
    tries[rail] = entry
    ok = False
    if code == 200 and isinstance(data, dict):
        if data.get("ok") is True or data.get("attempt_id") or data.get("id"):
            ok = True
        # sometimes returns attempt nested
        if isinstance(data.get("attempt"), dict):
            ok = True
        # business error still proves RPC callable post-revoke
        if data.get("ok") is False and data.get("error") not in (
            None,
            "forbidden",
            "permission_denied",
        ):
            # still callable
            pass
    if ok:
        success = {"rail": rail, **entry}
        # cleanup
        aid = data.get("attempt_id") or data.get("id") or (data.get("attempt") or {}).get("id")
        if aid:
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
                set status='cancelled', updated_at=timezone('utc', now())
                where id=%s::uuid
                  and lower(trim(coalesce(status,''))) not in ('payment_succeeded')
                """,
                (aid,),
            )
        break

# also SQL named with payment_rail
cur.execute("select set_config('request.jwt.claim.sub', %s, false)", (z.os.environ["PROD_TEST_BUYER_H1132_ID"],))
cur.execute("select set_config('request.jwt.claim.role', %s, false)", ("authenticated",))
cur.execute(
    "select set_config('request.jwt.claims', %s, false)",
    (json.dumps({"sub": z.os.environ["PROD_TEST_BUYER_H1132_ID"], "role": "authenticated"}),),
)
sql = {}
try:
    cur.execute(
        """
        select public.batata_commerce_checkout_begin(
          p_lines := %s::jsonb,
          p_shipping_method := %s,
          p_payment_rail := %s,
          p_delivery := %s::jsonb
        ) as v
        """,
        (
            json.dumps([{"product_id": pid, "quantity": 1}]),
            "mao",
            (success or {}).get("rail") or "stripe",
            json.dumps({"shipping_modality": "hand_delivery"}),
        ),
    )
    sql = {"ok": True, "v": cur.fetchone()["v"]}
    v = sql["v"]
    if isinstance(v, dict):
        aid = v.get("attempt_id") or v.get("id")
        if aid:
            cur.execute(
                "update public.commerce_checkout_holds set status='released', released_at=timezone('utc', now()) where attempt_id=%s::uuid and status='active'",
                (aid,),
            )
            cur.execute(
                "update public.commerce_checkout_attempts set status='cancelled', updated_at=timezone('utc', now()) where id=%s::uuid and lower(trim(coalesce(status,''))) not in ('payment_succeeded')",
                (aid,),
            )
except Exception as e:
    conn.rollback()
    sql = {"ok": False, "err": str(e)[:400]}

# refund alive refined
refund = {}
for body in [
    {"order_id": "00000000-0000-0000-0000-000000000001"},
    {"p_order_id": "00000000-0000-0000-0000-000000000001"},
    {},
]:
    code, data = z.http("POST", f"{url}/functions/v1/refund-order", sh, body)
    refund[str(list(body.keys()))] = {
        "http": code,
        "body": data if not isinstance(data, str) else data[:400],
        "platform_404": isinstance(data, dict)
        and (
            data.get("code") in ("NOT_FOUND",)
            or "Requested function was not found" in json.dumps(data)
        ),
    }

# quote hand again for completeness
code_q, data_q = z.http(
    "POST",
    f"{url}/rest/v1/rpc/batata_commerce_quote_shipping_cents",
    bh,
    {
        "p_shipping_method": "mao",
        "p_lines": [{"product_id": pid, "quantity": 1}],
        "p_delivery": {"shipping_modality": "hand_delivery"},
    },
)

out = {
    "product_id": pid,
    "begin_def_head": head,
    "rail_literals_guess": rails,
    "begin_rest_by_rail": tries,
    "begin_success": success,
    "sql_begin": sql,
    "quote_hand": {"http": code_q, "body": data_q},
    "refund_refined": refund,
}
(OUT / "12_begin_with_payment_rail.json").write_text(
    json.dumps(out, indent=2, ensure_ascii=False, default=str), encoding="utf-8"
)

# summarize
summary = {
    "quote_hand_http": code_q,
    "success_rail": (success or {}).get("rail"),
    "success_http": (success or {}).get("http"),
    "success_body_keys": list((success or {}).get("body", {}).keys())
    if isinstance((success or {}).get("body"), dict)
    else None,
    "success_ok_field": ((success or {}).get("body") or {}).get("ok")
    if isinstance((success or {}).get("body"), dict)
    else None,
    "sql_ok": sql.get("ok"),
    "refund_https": {k: v["http"] for k, v in refund.items()},
    "any_refund_not_platform_404": any(v["http"] != 404 or not v["platform_404"] for v in refund.values()),
    "rails_http": {k: v["http"] for k, v in tries.items()},
}
print(json.dumps(summary, indent=2, ensure_ascii=False, default=str))
conn.close()
