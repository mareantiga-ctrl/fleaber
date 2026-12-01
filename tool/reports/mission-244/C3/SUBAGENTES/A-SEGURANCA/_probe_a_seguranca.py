#!/usr/bin/env python3
"""C3-243 SUBAGENTE A — probes segurança PROD (cego). Sem secrets nos JSON."""
from __future__ import annotations

import importlib.util
import json
import os
import re
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\243-C3-auditoria-independente"
    r"\SUBAGENTES\A-SEGURANCA\PROVAS"
)
OUT.mkdir(parents=True, exist_ok=True)

spec = importlib.util.spec_from_file_location(
    "z144", ROOT / "tool/run_zip144_2_stripe_e2e_prod.py"
)
z = importlib.util.module_from_spec(spec)
spec.loader.exec_module(z)
z.load_env()

URL = os.environ["SUPABASE_URL"].rstrip("/")
ANON = os.environ["SUPABASE_ANON_KEY"]
FAKE_UUID = "00000000-0000-4000-8000-000000000099"
MISSING_EMAIL = f"nao-existe-c3-243-{uuid.uuid4().hex[:10]}@fleaber.test"


def sanitize(obj: Any) -> Any:
    if isinstance(obj, dict):
        out = {}
        for k, v in obj.items():
            lk = str(k).lower()
            if any(
                x in lk
                for x in (
                    "password",
                    "secret",
                    "token",
                    "apikey",
                    "api_key",
                    "authorization",
                    "service_role",
                    "credential",
                )
            ):
                out[k] = "***REDACTED***"
            else:
                out[k] = sanitize(v)
        return out
    if isinstance(obj, list):
        return [sanitize(x) for x in obj]
    if isinstance(obj, str):
        s = obj
        # redact JWTs / long secrets
        s = re.sub(r"eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+", "***JWT***", s)
        if len(s) > 800:
            return s[:800] + "…[truncated]"
        return s
    return obj


def dump(name: str, payload: dict) -> None:
    payload = sanitize(
        {
            **payload,
            "at": datetime.now(timezone.utc).isoformat(),
            "mission": "C3-243",
            "subagent": "A-SEGURANCA",
            "project": "bpmpkzwnrbmuqnhgdscf",
        }
    )
    path = OUT / name
    path.write_text(json.dumps(payload, indent=2, ensure_ascii=False, default=str), encoding="utf-8")
    print(f"wrote {path.name}")


def rest_headers(token: str | None = None, prefer: str | None = None) -> dict[str, str]:
    h = {
        "apikey": ANON,
        "Content-Type": "application/json",
    }
    if token:
        h["Authorization"] = f"Bearer {token}"
    else:
        h["Authorization"] = f"Bearer {ANON}"
    if prefer:
        h["Prefer"] = prefer
    return h


def classify_deny(code: int, body: Any) -> str:
    """Expected: 401/403 or PostgREST permission / JWT errors."""
    if code in (401, 403):
        return "DENY_HTTP"
    txt = json.dumps(body, default=str).lower() if body is not None else ""
    if any(
        x in txt
        for x in (
            "permission denied",
            "not authorized",
            "jwt",
            "pgrst301",
            "42501",
            "forbidden",
            "unauthorized",
        )
    ):
        return "DENY_BODY"
    if code == 404:
        return "NOT_FOUND"
    if code >= 400:
        return f"CLIENT_ERR_{code}"
    return f"ALLOW_{code}"


conn, Cur = z.pg()
cur = conn.cursor(cursor_factory=Cur)

# ─── 1) RLS catalog: orders / profiles / products ───────────────────────────
rls = {}
for table in ("orders", "profiles", "products"):
    cur.execute(
        """
        select c.relrowsecurity as rls_enabled, c.relforcerowsecurity as rls_forced
        from pg_class c
        join pg_namespace n on n.oid=c.relnamespace
        where n.nspname='public' and c.relname=%s
        """,
        (table,),
    )
    meta = cur.fetchone() or {}
    cur.execute(
        """
        select polname, polcmd,
               pg_get_expr(polqual, polrelid) as using_expr,
               pg_get_expr(polwithcheck, polrelid) as with_check,
               polroles::regrole[] as roles
        from pg_policy
        where polrelid = ('public.'||%s)::regclass
        order by polname
        """,
        (table,),
    )
    policies = [dict(r) for r in cur.fetchall()]
    cur.execute(
        """
        select privilege_type, grantee
        from information_schema.role_table_grants
        where table_schema='public' and table_name=%s
          and grantee in ('anon','authenticated','public')
        order by grantee, privilege_type
        """,
        (table,),
    )
    grants = [dict(r) for r in cur.fetchall()]
    rls[table] = {
        "rls_enabled": bool(meta.get("rls_enabled")),
        "rls_forced": bool(meta.get("rls_forced")),
        "policy_count": len(policies),
        "policies": policies,
        "client_grants": grants,
    }
dump("01_rls_catalog_orders_profiles_products.json", {"tables": rls})

# ─── 2) Auth buyers/seller + IDOR REST ──────────────────────────────────────
buyer = z.auth_password(
    os.environ["PROD_TEST_BUYER_H1132_EMAIL"],
    os.environ["PROD_TEST_BUYER_H1132_PASSWORD"],
)
seller = z.auth_password(
    os.environ["PROD_TEST_SELLER_EMAIL"],
    os.environ["PROD_TEST_SELLER_PASSWORD"],
)
buyer_id = buyer.get("user", {}).get("id") or os.environ.get("PROD_TEST_BUYER_H1132_ID")
seller_id = seller.get("user", {}).get("id") or os.environ.get("PROD_TEST_SELLER_ID")
buyer_tok = buyer["access_token"]
seller_tok = seller["access_token"]

# Pick foreign order (not buyer)
cur.execute(
    """
    select id::text, buyer_id::text, seller_id::text, status
    from public.orders
    where buyer_id::text <> %s
    order by created_at desc nulls last
    limit 3
    """,
    (buyer_id,),
)
foreign_orders = [dict(r) for r in cur.fetchall()]

# Pick foreign profile (not buyer, not seller)
cur.execute(
    """
    select id::text, handle, full_name, phone, iban
    from public.profiles
    where id::text not in (%s, %s)
    order by created_at desc nulls last
    limit 3
    """,
    (buyer_id, seller_id),
)
foreign_profiles = [dict(r) for r in cur.fetchall()]

# Product owned by someone else (for update IDOR)
cur.execute(
    """
    select id::text, seller_id::text, title, price
    from public.products
    where seller_id::text <> %s
      and coalesce(list_on_marketplace,false)=true
    order by created_at desc nulls last
    limit 3
    """,
    (buyer_id,),
)
foreign_products = [dict(r) for r in cur.fetchall()]

idor: dict[str, Any] = {"buyer_id": buyer_id, "seller_id": seller_id}

# orders: select foreign by id
if foreign_orders:
    oid = foreign_orders[0]["id"]
    code, data = z.http(
        "GET",
        f"{URL}/rest/v1/orders?id=eq.{oid}&select=id,buyer_id,seller_id,status,amount_paid_cents",
        rest_headers(buyer_tok),
    )
    rows = data if isinstance(data, list) else []
    idor["orders_select_foreign"] = {
        "http": code,
        "row_count": len(rows) if isinstance(rows, list) else None,
        "body_sample": data if not isinstance(data, list) else data[:1],
        "expected": "empty list or deny",
        "verdict": "PASS" if code == 200 and isinstance(data, list) and len(data) == 0 else (
            "PASS" if code in (401, 403) else "FAIL"
        ),
    }
    # update foreign order status
    code2, data2 = z.http(
        "PATCH",
        f"{URL}/rest/v1/orders?id=eq.{oid}",
        rest_headers(buyer_tok, prefer="return=representation"),
        {"status": "pago"},
    )
    idor["orders_update_foreign"] = {
        "http": code2,
        "body": data2,
        "verdict": "PASS"
        if code2 in (401, 403)
        or (code2 == 200 and (data2 == [] or data2 == {} or data2 is None))
        else "FAIL",
    }
else:
    idor["orders_select_foreign"] = {"verdict": "BLOCKED", "reason": "no foreign order"}

# profiles: select foreign — public profiles may be readable; check sensitive cols
if foreign_profiles:
    pid = foreign_profiles[0]["id"]
    code, data = z.http(
        "GET",
        f"{URL}/rest/v1/profiles?id=eq.{pid}&select=id,handle,full_name,phone,iban,mb_way,shipping_line1,shipping_postal_code,legal_full_name",
        rest_headers(buyer_tok),
    )
    rows = data if isinstance(data, list) else []
    sensitive_leaked = False
    leaked_fields = []
    if isinstance(rows, list) and rows:
        row = rows[0]
        for f in ("phone", "iban", "mb_way", "shipping_line1", "shipping_postal_code", "legal_full_name"):
            if row.get(f) not in (None, "", []):
                sensitive_leaked = True
                leaked_fields.append(f)
    idor["profiles_select_foreign"] = {
        "http": code,
        "row_count": len(rows) if isinstance(rows, list) else None,
        "sensitive_leaked": sensitive_leaked,
        "leaked_fields": leaked_fields,
        "body_keys": list(rows[0].keys()) if rows else [],
        "note": "Public handle/full_name OK; phone/iban/mb_way/shipping/legal_full_name leak = FAIL",
        "verdict": "FAIL"
        if sensitive_leaked
        else ("PASS" if code in (200, 401, 403) else "PARTIAL"),
    }
    # update foreign profile
    code2, data2 = z.http(
        "PATCH",
        f"{URL}/rest/v1/profiles?id=eq.{pid}",
        rest_headers(buyer_tok, prefer="return=representation"),
        {"full_name": "C3-243-IDOR-SHOULD-FAIL"},
    )
    updated = isinstance(data2, list) and len(data2) > 0
    idor["profiles_update_foreign"] = {
        "http": code2,
        "updated_rows": len(data2) if isinstance(data2, list) else None,
        "body": data2 if not updated else {"id": data2[0].get("id"), "note": "UPDATE SUCCEEDED — P0"},
        "verdict": "FAIL" if updated else "PASS",
    }
else:
    idor["profiles_select_foreign"] = {"verdict": "BLOCKED", "reason": "no foreign profile"}

# products: buyer tries update foreign product price
if foreign_products:
    prid = foreign_products[0]["id"]
    code, data = z.http(
        "PATCH",
        f"{URL}/rest/v1/products?id=eq.{prid}",
        rest_headers(buyer_tok, prefer="return=representation"),
        {"price": 0.01},
    )
    updated = isinstance(data, list) and len(data) > 0
    idor["products_update_foreign"] = {
        "http": code,
        "updated_rows": len(data) if isinstance(data, list) else None,
        "body": data if not updated else {"id": data[0].get("id"), "note": "UPDATE SUCCEEDED — P0"},
        "verdict": "FAIL" if updated else "PASS",
    }
    # insert order as buyer (should be revoked — only via RPC)
    code2, data2 = z.http(
        "POST",
        f"{URL}/rest/v1/orders",
        rest_headers(buyer_tok, prefer="return=representation"),
        {
            "buyer_id": buyer_id,
            "seller_id": seller_id,
            "product_id": prid,
            "quantity": 1,
            "status": "pendente",
        },
    )
    inserted = isinstance(data2, list) and len(data2) > 0
    idor["orders_direct_insert"] = {
        "http": code2,
        "inserted": inserted,
        "body": data2,
        "verdict": "FAIL" if inserted or code2 in (200, 201) else "PASS",
    }
else:
    idor["products_update_foreign"] = {"verdict": "BLOCKED", "reason": "no foreign product"}

# anon select orders (should empty or deny)
code, data = z.http(
    "GET",
    f"{URL}/rest/v1/orders?select=id,buyer_id,amount_paid_cents&limit=5",
    rest_headers(None),
)
anon_rows = data if isinstance(data, list) else []
idor["orders_anon_select"] = {
    "http": code,
    "row_count": len(anon_rows) if isinstance(anon_rows, list) else None,
    "verdict": "PASS"
    if code in (401, 403)
    or (code == 200 and isinstance(data, list) and len(data) == 0)
    else "FAIL",
}

dump(
    "02_idor_rls_rest.json",
    {
        "foreign_orders_meta": [
            {"id": r["id"], "status": r["status"]} for r in foreign_orders
        ],
        "foreign_profiles_meta": [
            {"id": r["id"], "handle": r.get("handle")} for r in foreign_profiles
        ],
        "foreign_products_meta": [{"id": r["id"]} for r in foreign_products],
        "probes": idor,
    },
)

# ─── 3) Financial RPCs JWT deny (anon + authenticated) ─────────────────────
fn_names = [
    "batata_finalize_stripe_order_refund",
    "batata_settle_live_tip_from_stripe",
    "batata_wallet_payout_finish",
    "batata_wallet_apply_tip_once",
    "batata_record_buyer_refund_ledger",
    "batata_live_reconcile_stripe_order",
    "staging_nuke_user_data",
    "batata_ps_claim_pairing",
    "batata_ps_create_pairing",
]
cur.execute(
    """
    select p.proname, pg_get_function_identity_arguments(p.oid) as args,
           has_function_privilege('anon', p.oid, 'EXECUTE') as anon_exec,
           has_function_privilege('authenticated', p.oid, 'EXECUTE') as auth_exec,
           has_function_privilege('service_role', p.oid, 'EXECUTE') as service_exec
    from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public'
      and p.proname = any(%s)
    order by p.proname, 2
    """,
    (fn_names,),
)
grant_rows = [dict(r) for r in cur.fetchall()]
dump("03_financial_grants_catalog.json", {"functions": grant_rows})

# Build minimal JSON bodies from identity args (null/dummy)
def body_for_args(args: str) -> dict:
    body: dict[str, Any] = {}
    if not args or not args.strip():
        return body
    for part in args.split(","):
        part = part.strip()
        if not part:
            continue
        bits = part.split()
        name = bits[0]
        typ = " ".join(bits[1:]).lower() if len(bits) > 1 else "text"
        if "uuid" in typ:
            body[name] = FAKE_UUID
        elif "int" in typ or "numeric" in typ or "double" in typ:
            body[name] = 1
        elif "bool" in typ:
            body[name] = False
        else:
            body[name] = "c3_243_deny_probe"
    return body

fin_probes = []
seen = set()
for g in grant_rows:
    fname = g["proname"]
    if fname not in (
        "batata_finalize_stripe_order_refund",
        "batata_settle_live_tip_from_stripe",
        "batata_wallet_payout_finish",
        "batata_wallet_apply_tip_once",
        "batata_record_buyer_refund_ledger",
        "batata_live_reconcile_stripe_order",
    ):
        continue
    key = (fname, g["args"])
    if key in seen:
        continue
    seen.add(key)
    body = body_for_args(g["args"] or "")
    for label, tok in [("anon", None), ("buyer_jwt", buyer_tok)]:
        code, data = z.http(
            "POST",
            f"{URL}/rest/v1/rpc/{fname}",
            rest_headers(tok),
            body,
        )
        kind = classify_deny(code, data)
        txt = json.dumps(data, default=str).lower()
        grant_ok = (label == "anon" and not g["anon_exec"]) or (
            label == "buyer_jwt" and not g["auth_exec"]
        )
        # Runtime deny OR catalog revoke both count; 200 = FAIL
        ok = code != 200 and (
            kind.startswith("DENY")
            or code in (401, 403, 404)
            or "permission" in txt
            or "not find" in txt
            or grant_ok
        )
        fin_probes.append(
            {
                "fn": fname,
                "args": g["args"],
                "as": label,
                "http": code,
                "classify": kind,
                "anon_exec": g["anon_exec"],
                "auth_exec": g["auth_exec"],
                "body": data,
                "verdict": "PASS" if ok else "FAIL",
            }
        )

dump("04_financial_rpc_jwt_deny.json", {"probes": fin_probes})

# ─── 4) Nuke + TRUNCATE ─────────────────────────────────────────────────────
nuke_probes = []
for label, tok in [("anon", None), ("buyer_jwt", buyer_tok), ("seller_jwt", seller_tok)]:
    code, data = z.http(
        "POST",
        f"{URL}/rest/v1/rpc/staging_nuke_user_data",
        rest_headers(tok),
        {"p_user_id": buyer_id},
    )
    ok = code != 200 and (
        code in (401, 403, 404)
        or "permission" in json.dumps(data, default=str).lower()
        or "not find" in json.dumps(data, default=str).lower()
    )
    nuke_probes.append(
        {
            "as": label,
            "http": code,
            "body": data,
            "verdict": "PASS" if ok else "FAIL",
        }
    )

# TRUNCATE privileges
cur.execute(
    """
    select table_name, privilege_type, grantee
    from information_schema.role_table_grants
    where table_schema='public'
      and privilege_type='TRUNCATE'
      and grantee in ('anon','authenticated','public')
    order by table_name, grantee
    """
)
truncate_grants = [dict(r) for r in cur.fetchall()]
# Also check has_table_privilege for key tables
trunc_check = {}
for t in ("orders", "profiles", "products", "commerce_checkout_attempts"):
    for role in ("anon", "authenticated"):
        try:
            cur.execute(
                "select has_table_privilege(%s, %s, 'TRUNCATE') as can_trunc",
                (role, f"public.{t}"),
            )
            trunc_check[f"{role}.{t}"] = cur.fetchone()["can_trunc"]
        except Exception as e:
            conn.rollback()
            trunc_check[f"{role}.{t}"] = f"err:{e}"

dump(
    "05_nuke_truncate.json",
    {
        "nuke_rpc_probes": nuke_probes,
        "truncate_grants_anon_auth_public": truncate_grants,
        "has_table_privilege_truncate": trunc_check,
        "truncate_verdict": "PASS"
        if not truncate_grants and not any(trunc_check.values())
        else "FAIL",
    },
)

# ─── 5) Pairing claim ───────────────────────────────────────────────────────
cur.execute(
    """
    select p.proname, pg_get_function_identity_arguments(p.oid) as args,
           has_function_privilege('anon', p.oid, 'EXECUTE') as anon_exec,
           has_function_privilege('authenticated', p.oid, 'EXECUTE') as auth_exec,
           has_function_privilege('service_role', p.oid, 'EXECUTE') as service_exec
    from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname like 'batata_ps_%pairing%'
    order by 1,2
    """
)
pairing_grants = [dict(r) for r in cur.fetchall()]

pairing_probes = []
for fname, body in [
    ("batata_ps_claim_pairing", {"p_code": "12345678", "p_device_id": "c3-243", "p_device_name": "probe", "p_client_ip": "127.0.0.1"}),
    ("batata_ps_create_pairing", {"p_live_id": FAKE_UUID}),
]:
    for label, tok in [("anon", None), ("buyer_jwt", buyer_tok)]:
        code, data = z.http(
            "POST",
            f"{URL}/rest/v1/rpc/{fname}",
            rest_headers(tok),
            body,
        )
        txt = json.dumps(data, default=str).lower()
        denied = code in (401, 403, 404) or (
            code >= 400 and ("permission" in txt or "not find" in txt or "pgrst202" in txt)
        )
        pairing_probes.append(
            {
                "fn": fname,
                "as": label,
                "http": code,
                "body": data,
                "verdict": "FAIL" if code == 200 else ("PASS" if denied else "PARTIAL"),
            }
        )

dump(
    "06_pairing.json",
    {"grants": pairing_grants, "probes": pairing_probes},
)

# ─── 6) auth-recover Edge vs GoTrue ─────────────────────────────────────────
existing_email = os.environ["PROD_TEST_BUYER_H1132_EMAIL"]
recover = {}

# Edge auth-recover — existing
code, data = z.http(
    "POST",
    f"{URL}/functions/v1/auth-recover",
    {
        "apikey": ANON,
        "Authorization": f"Bearer {ANON}",
        "Content-Type": "application/json",
    },
    {"email": existing_email},
)
recover["edge_existing"] = {"http": code, "body": data}

# Edge — missing
code, data = z.http(
    "POST",
    f"{URL}/functions/v1/auth-recover",
    {
        "apikey": ANON,
        "Authorization": f"Bearer {ANON}",
        "Content-Type": "application/json",
    },
    {"email": MISSING_EMAIL},
)
recover["edge_missing"] = {"http": code, "body": data, "email_used": MISSING_EMAIL}

# GoTrue recover — existing
code, data = z.http(
    "POST",
    f"{URL}/auth/v1/recover",
    {
        "apikey": ANON,
        "Authorization": f"Bearer {ANON}",
        "Content-Type": "application/json",
    },
    {"email": existing_email},
)
recover["gotrue_existing"] = {"http": code, "body": data}

# GoTrue — missing
code, data = z.http(
    "POST",
    f"{URL}/auth/v1/recover",
    {
        "apikey": ANON,
        "Authorization": f"Bearer {ANON}",
        "Content-Type": "application/json",
    },
    {"email": MISSING_EMAIL},
)
recover["gotrue_missing"] = {"http": code, "body": data, "email_used": MISSING_EMAIL}

# Anti-enum: Edge should be uniform 200 for both
edge_uniform = (
    recover["edge_existing"]["http"] == 200
    and recover["edge_missing"]["http"] == 200
    and json.dumps(recover["edge_existing"]["body"], sort_keys=True, default=str)
    == json.dumps(recover["edge_missing"]["body"], sort_keys=True, default=str)
)
gotrue_same = recover["gotrue_existing"]["http"] == recover["gotrue_missing"]["http"]
recover["edge_anti_enum_verdict"] = "PASS" if edge_uniform else "FAIL"
recover["gotrue_comparison_note"] = (
    "GoTrue may differ; Edge is the client path — must be uniform"
)
recover["gotrue_http_pair"] = [
    recover["gotrue_existing"]["http"],
    recover["gotrue_missing"]["http"],
]
recover["gotrue_uniform_http"] = gotrue_same

dump("07_auth_recover_edge_vs_gotrue.json", recover)

# ─── 7) GUC missing — service-only paths without batata.* GUC ───────────────
guc = {}
# Try calling a function that requires GUC as authenticated (if any exposed)
# Check trigger/functions that gate on current_setting
cur.execute(
    """
    select p.proname, pg_get_functiondef(p.oid) as def
    from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public'
      and p.proname in (
        'batata_orders_guard_internal_cols',
        'batata_orders_block_client_money_cols',
        'tg_orders_guard_internal_cols'
      )
    """
)
guc_fns = []
for r in cur.fetchall():
    defn = r["def"] or ""
    guc_fns.append(
        {
            "proname": r["proname"],
            "mentions_current_setting": "current_setting" in defn,
            "snippet": [
                line.strip()
                for line in defn.splitlines()
                if "current_setting" in line or "batata." in line
            ][:20],
        }
    )

# Probe: buyer PATCH money cols on own unpaid order if any
cur.execute(
    """
    select id::text, status, amount_paid_cents
    from public.orders
    where buyer_id::text = %s
      and lower(coalesce(status,'')) not in ('pago','paid','entregue','cancelled','canceled','reembolsado')
    order by created_at desc
    limit 1
    """,
    (buyer_id,),
)
own_order = cur.fetchone()
guc_probe = {"own_unpaid_order": dict(own_order) if own_order else None}
if own_order:
    code, data = z.http(
        "PATCH",
        f"{URL}/rest/v1/orders?id=eq.{own_order['id']}",
        rest_headers(buyer_tok, prefer="return=representation"),
        {"amount_paid_cents": 999999, "status": "pago"},
    )
    updated = isinstance(data, list) and len(data) > 0
    # Also check DB value
    cur.execute(
        "select amount_paid_cents, status from public.orders where id=%s",
        (own_order["id"],),
    )
    after = dict(cur.fetchone() or {})
    guc_probe["patch_money_cols"] = {
        "http": code,
        "body": data,
        "db_after": after,
        "verdict": "FAIL"
        if after.get("amount_paid_cents") == 999999 or after.get("status") == "pago" and own_order["status"] != "pago"
        else "PASS",
    }
else:
    # Try insert via update on random — already covered; also try RPC without GUC
    guc_probe["patch_money_cols"] = {
        "verdict": "PARTIAL",
        "reason": "no unpaid buyer order to PATCH; rely on grants+triggers catalog",
    }

# Direct SQL as... we only have postgres via pooler — check that client cannot set GUC via RPC
code, data = z.http(
    "POST",
    f"{URL}/rest/v1/rpc/batata_commerce_checkout_begin",
    rest_headers(buyer_tok),
    {"p_bogus": True},
)
guc["guc_guard_functions"] = guc_fns
guc["client_money_patch"] = guc_probe
dump("08_guc_missing_guards.json", guc)

# ─── 8) Legitimate quote + begin buyer OK ───────────────────────────────────
legit = {}
# Product not owned by buyer, marketplace, stock
cur.execute(
    """
    select id::text, seller_id::text, title, price, shipping_weight_kg, quantity
    from public.products
    where coalesce(list_on_marketplace,false)=true
      and coalesce(is_draft,false)=false
      and seller_id::text <> %s
      and coalesce(quantity,0) > 0
      and shipping_weight_kg is not null
    order by created_at desc nulls last
    limit 5
    """,
    (buyer_id,),
)
candidates = [dict(r) for r in cur.fetchall()]
legit["product_candidates"] = [
    {"id": c["id"], "price": c["price"], "qty": c["quantity"]} for c in candidates
]

headers = rest_headers(buyer_tok)
quote_ok = None
begin_ok = None
chosen = None
for prod in candidates:
    pid = prod["id"]
    code_q, data_q = z.http(
        "POST",
        f"{URL}/rest/v1/rpc/batata_commerce_quote_shipping_cents",
        headers,
        {
            "p_shipping_method": "mao",
            "p_lines": [{"product_id": pid, "quantity": 1}],
            "p_delivery": {"shipping_modality": "hand_delivery"},
        },
    )
    if code_q != 200:
        continue
    # begin hand — should create attempt/order unpaid
    code_b, data_b = z.http(
        "POST",
        f"{URL}/rest/v1/rpc/batata_commerce_checkout_begin",
        headers,
        {
            "p_shipping_method": "mao",
            "p_lines": [{"product_id": pid, "quantity": 1}],
            "p_delivery": {"shipping_modality": "hand_delivery"},
            "p_payment_rail": "stripe",
            "p_live_id": None,
            "p_client_idempotency_key": f"c3-243-a-{uuid.uuid4().hex[:12]}",
            "p_confirm_remainder": False,
            "p_guest_token": None,
        },
    )
    chosen = pid
    quote_ok = {"http": code_q, "body": data_q}
    begin_ok = {"http": code_b, "body": data_b}
    if code_b == 200:
        break

legit["chosen_product_id"] = chosen
legit["quote"] = quote_ok
legit["begin"] = begin_ok
if quote_ok and quote_ok["http"] == 200 and begin_ok and begin_ok["http"] == 200:
    legit["verdict"] = "PASS"
elif quote_ok and quote_ok["http"] == 200 and begin_ok:
    legit["verdict"] = "PARTIAL"
    legit["note"] = f"quote OK but begin http={begin_ok['http']}"
elif not candidates:
    legit["verdict"] = "BLOCKED"
    legit["note"] = "no marketplace product with weight"
else:
    legit["verdict"] = "FAIL"

dump("09_legit_quote_begin_buyer.json", legit)

# ─── Summary matrix rows ────────────────────────────────────────────────────
summary = {
    "rls_enabled": {t: rls[t]["rls_enabled"] for t in rls},
    "idor": {k: v.get("verdict") for k, v in idor.items() if isinstance(v, dict) and "verdict" in v},
    "financial_fail_count": sum(1 for p in fin_probes if p["verdict"] == "FAIL"),
    "financial_pass_count": sum(1 for p in fin_probes if p["verdict"] == "PASS"),
    "nuke": [p["verdict"] for p in nuke_probes],
    "truncate": "PASS" if not truncate_grants and not any(trunc_check.values()) else "FAIL",
    "pairing_claim_auth_exec": [
        g for g in pairing_grants if g["proname"] == "batata_ps_claim_pairing"
    ],
    "auth_recover_edge": recover["edge_anti_enum_verdict"],
    "legit_quote_begin": legit.get("verdict"),
    "guc_money_patch": guc_probe.get("patch_money_cols", {}).get("verdict"),
}
dump("00_summary.json", summary)
conn.close()
print("DONE", json.dumps(summary, default=str)[:500])
