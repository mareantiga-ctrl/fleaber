"""Deepen E05 begin signature + E03 refund-order 404."""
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
out: dict = {}

cur.execute(
    """
    select p.oid::regprocedure::text as sig,
           pg_get_function_identity_arguments(p.oid) as args,
           pg_get_function_arguments(p.oid) as args_full
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname = 'batata_commerce_checkout_begin'
    order by 1
    """
)
out["begin_sigs"] = [dict(r) for r in cur.fetchall()]

cur.execute(
    """
    select p.proname, pg_get_function_identity_arguments(p.oid) as args
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname ilike '%checkout%begin%'
    order by 1,2
    """
)
out["begin_like"] = [dict(r) for r in cur.fetchall()]

# grants on begin
cur.execute(
    """
    select p.oid::regprocedure::text as sig,
           has_function_privilege('anon', p.oid, 'EXECUTE') as anon_exec,
           has_function_privilege('authenticated', p.oid, 'EXECUTE') as auth_exec,
           has_function_privilege('service_role', p.oid, 'EXECUTE') as service_exec
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = 'batata_commerce_checkout_begin'
    """
)
out["begin_grants"] = [dict(r) for r in cur.fetchall()]

# edge function catalog if visible
for label, q in [
    (
        "supabase_functions.functions",
        "select slug, name, status from supabase_functions.functions order by slug",
    ),
    (
        "net._http_response_sample",
        "select count(*)::int as n from net._http_response",
    ),
]:
    try:
        cur.execute(q)
        rows = cur.fetchall()
        out[label] = [dict(r) for r in rows]
    except Exception as e:
        conn.rollback()
        out[label] = {"err": str(e)[:300]}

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

# product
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
prod = cur.fetchone()
pid = prod["id"] if prod else None
out["product_id"] = pid

begin_attempts = {}
if pid and out["begin_sigs"]:
    # try common payload shapes matching discovered args
    candidates = []
    for sig in out["begin_sigs"]:
        args = (sig.get("args") or "").lower()
        candidates.append({"sig": sig["sig"], "args": sig["args"]})
        # heuristic payloads
        payloads = []
        if "p_items" in args or "p_lines" in args:
            key = "p_lines" if "p_lines" in args else "p_items"
            base = {key: [{"product_id": pid, "quantity": 1}]}
            if "p_shipping_method" in args:
                base["p_shipping_method"] = "mao"
            if "p_delivery" in args:
                base["p_delivery"] = {"shipping_modality": "hand_delivery"}
            if "p_shipping_modality" in args:
                base["p_shipping_modality"] = "hand"
            if "p_address" in args:
                base["p_address"] = {}
            if "p_bundle_id" in args:
                base["p_bundle_id"] = None
            payloads.append(base)
        # also try with Prefer header for overloaded
        for i, body in enumerate(payloads or [{"p_lines": [{"product_id": pid, "quantity": 1}]}]):
            code, data = z.http(
                "POST",
                f"{url}/rest/v1/rpc/batata_commerce_checkout_begin",
                bh,
                body,
            )
            begin_attempts[f"{sig['sig']}#{i}"] = {
                "http": code,
                "body": data if not isinstance(data, str) else data[:500],
                "payload_keys": list(body.keys()),
            }

# also try GET openapi path? skip
# Direct SQL begin as buyer JWT via set_config
if pid:
    cur.execute("select set_config('request.jwt.claim.sub', %s, false)", (z.os.environ["PROD_TEST_BUYER_H1132_ID"],))
    cur.execute("select set_config('request.jwt.claim.role', %s, false)", ("authenticated",))
    cur.execute(
        "select set_config('request.jwt.claims', %s, false)",
        (
            json.dumps(
                {"sub": z.os.environ["PROD_TEST_BUYER_H1132_ID"], "role": "authenticated"}
            ),
        ),
    )
    sql_tries = []
    for label, q, params in [
        (
            "begin_p_lines_mao",
            "select public.batata_commerce_checkout_begin(%s::jsonb, %s, %s::jsonb) as v",
            (
                json.dumps([{"product_id": pid, "quantity": 1}]),
                "mao",
                json.dumps({"shipping_modality": "hand_delivery"}),
            ),
        ),
    ]:
        # discover actual arg order from args_full
        pass
    # parse first signature arg order
    if out["begin_sigs"]:
        args_full = out["begin_sigs"][0].get("args_full") or ""
        out["begin_args_full0"] = args_full
        # build call dynamically
        try:
            # Prefer calling by named args in SQL
            cur.execute(
                """
                select public.batata_commerce_checkout_begin(
                  p_lines := %s::jsonb,
                  p_shipping_method := %s,
                  p_delivery := %s::jsonb
                ) as v
                """,
                (
                    json.dumps([{"product_id": pid, "quantity": 1}]),
                    "mao",
                    json.dumps({"shipping_modality": "hand_delivery"}),
                ),
            )
            sql_tries.append({"ok": True, "v": cur.fetchone()["v"]})
        except Exception as e:
            conn.rollback()
            sql_tries.append({"ok": False, "err": str(e)[:400]})
            # try alternate named sets from identity args
            args = out["begin_sigs"][0].get("args") or ""
            out["retry_args"] = args
            try:
                # dump function def head
                cur.execute(
                    """
                    select left(pg_get_functiondef(p.oid), 1500) as head
                    from pg_proc p
                    join pg_namespace n on n.oid=p.pronamespace
                    where n.nspname='public' and p.proname='batata_commerce_checkout_begin'
                    limit 1
                    """
                )
                out["begin_def_head"] = cur.fetchone()["head"]
            except Exception as e2:
                conn.rollback()
                out["begin_def_err"] = str(e2)[:300]
    out["sql_begin_tries"] = sql_tries

out["begin_rest_attempts"] = begin_attempts

# refund-order deepen: OPTIONS/GET/POST variants + service-looking
refund = {}
for method_body in [
    ("POST", {"order_id": "00000000-0000-0000-0000-000000000001"}),
    ("POST", {"p_order_id": "00000000-0000-0000-0000-000000000001"}),
    ("GET", None),
]:
    method, body = method_body
    code, data = z.http(
        method,
        f"{url}/functions/v1/refund-order",
        sh,
        body,
    )
    refund[f"{method}:{list((body or {}).keys())}"] = {
        "http": code,
        "body": data if not isinstance(data, (dict, list)) else json.loads(json.dumps(data, default=str)[:500]),
    }

# also try with anon only
code, data = z.http(
    "POST",
    f"{url}/functions/v1/refund-order",
    {"apikey": anon, "Authorization": f"Bearer {anon}", "Content-Type": "application/json"},
    {"order_id": "00000000-0000-0000-0000-000000000001"},
)
refund["anon_post"] = {"http": code, "body": data if isinstance(data, (dict, list, int)) else str(data)[:400]}

# list local edge folder names vs probe
local_edges = sorted(
    p.name for p in (ROOT / "supabase/functions").iterdir() if p.is_dir() and not p.name.startswith("_")
)
out["local_edge_dirs"] = local_edges
out["refund_probes"] = refund

# Check if 404 body is platform
out["refund_404_is_platform"] = False
rb = refund.get("POST:['order_id']", {}).get("body")
if isinstance(rb, dict) and ("Requested function was not found" in str(rb) or rb.get("code") == "NOT_FOUND"):
    out["refund_404_is_platform"] = True
elif isinstance(rb, str) and "not found" in rb.lower():
    out["refund_404_is_platform"] = True

(OUT / "11_deepen_begin_refund.json").write_text(
    json.dumps(out, indent=2, ensure_ascii=False, default=str), encoding="utf-8"
)
print(json.dumps({
    "begin_sigs": out.get("begin_sigs"),
    "begin_rest_n": len(begin_attempts),
    "begin_rest_sample": {k: {"http": v["http"], "body": str(v.get("body"))[:180]} for k,v in list(begin_attempts.items())[:5]},
    "sql_begin": out.get("sql_begin_tries"),
    "refund": {k: v.get("http") for k,v in refund.items()},
    "refund_404_platform": out.get("refund_404_is_platform"),
    "has_local_refund": "refund-order" in local_edges,
}, indent=2, ensure_ascii=False, default=str))
conn.close()
