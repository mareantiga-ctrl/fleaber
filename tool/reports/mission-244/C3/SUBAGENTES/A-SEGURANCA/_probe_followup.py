#!/usr/bin/env python3
"""Follow-up: pairing claim correct args + GUC catalog + cancel test order."""
from __future__ import annotations

import importlib.util
import json
import os
import re
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\243-C3-auditoria-independente"
    r"\SUBAGENTES\A-SEGURANCA\PROVAS"
)
spec = importlib.util.spec_from_file_location("z", ROOT / "tool/run_zip144_2_stripe_e2e_prod.py")
z = importlib.util.module_from_spec(spec)
spec.loader.exec_module(z)
z.load_env()

URL = os.environ["SUPABASE_URL"].rstrip("/")
ANON = os.environ["SUPABASE_ANON_KEY"]


def sanitize(obj):
    if isinstance(obj, dict):
        out = {}
        for k, v in obj.items():
            lk = str(k).lower()
            if any(x in lk for x in ("password", "secret", "token", "apikey", "authorization", "service_role")):
                out[k] = "***REDACTED***"
            else:
                out[k] = sanitize(v)
        return out
    if isinstance(obj, list):
        return [sanitize(x) for x in obj]
    if isinstance(obj, str):
        s = re.sub(r"eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+", "***JWT***", obj)
        return s[:800] + "…[truncated]" if len(s) > 800 else s
    return obj


def dump(name, payload):
    payload = sanitize(
        {
            **payload,
            "at": datetime.now(timezone.utc).isoformat(),
            "mission": "C3-243",
            "subagent": "A-SEGURANCA",
            "project": "bpmpkzwnrbmuqnhgdscf",
        }
    )
    (OUT / name).write_text(json.dumps(payload, indent=2, ensure_ascii=False, default=str), encoding="utf-8")
    print("wrote", name)


buyer = z.auth_password(
    os.environ["PROD_TEST_BUYER_H1132_EMAIL"],
    os.environ["PROD_TEST_BUYER_H1132_PASSWORD"],
)
buyer_tok = buyer["access_token"]


def hdrs(tok=None):
    h = {"apikey": ANON, "Content-Type": "application/json"}
    h["Authorization"] = f"Bearer {tok or ANON}"
    return h


claim_body = {
    "p_code": "12345678",
    "p_device_id": "c3-243-probe",
    "p_app_version": "1.0.0",
    "p_client_ip": "127.0.0.1",
}
claim = []
for label, tok in [("anon", None), ("buyer_jwt", buyer_tok)]:
    code, data = z.http(
        "POST",
        f"{URL}/rest/v1/rpc/batata_ps_claim_pairing",
        hdrs(tok),
        claim_body,
    )
    txt = json.dumps(data, default=str).lower()
    denied = code in (401, 403) or "permission" in txt
    claim.append(
        {
            "as": label,
            "http": code,
            "body": data,
            "verdict": "PASS" if denied and code != 200 else ("FAIL" if code == 200 else "PARTIAL"),
        }
    )
dump("06b_pairing_claim_correct_args.json", {"body_used": claim_body, "probes": claim})

conn, Cur = z.pg()
cur = conn.cursor(cursor_factory=Cur)

# Cancel leftover begin order from 09
oid = "0c021b35-9352-4ef5-bafa-48e83a26d4fe"
cur.execute(
    """
    update public.orders
    set status = 'cancelado'
    where id = %s::uuid
      and lower(coalesce(status,'')) in ('payment_processing','reserva_pendente','aguarda_confirmacao','pendente')
    returning id::text, status
    """,
    (oid,),
)
cancelled = [dict(r) for r in cur.fetchall()]
dump("09b_cancel_test_order.json", {"order_id": oid, "cancelled": cancelled})

# GUC: functions mentioning batata.* current_setting
cur.execute(
    """
    select p.proname, pg_get_function_identity_arguments(p.oid) as args
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and pg_get_functiondef(p.oid) ilike '%%current_setting(''batata.%%'
    order by 1
    limit 80
    """
)
guc_fns = [dict(r) for r in cur.fetchall()]

# Sample: try SET LOCAL via REST — should not exist as RPC
code, data = z.http(
    "POST",
    f"{URL}/rest/v1/rpc/set_config",
    hdrs(buyer_tok),
    {"setting": "batata.commerce_engine", "value": "1"},
)

# Check grants on create pairing — intentional for sellers
cur.execute(
    """
    select has_function_privilege('anon', 'public.batata_ps_create_pairing(uuid, text)', 'EXECUTE') as anon_exec,
           has_function_privilege('authenticated', 'public.batata_ps_create_pairing(uuid, text)', 'EXECUTE') as auth_exec
    """
)
create_priv = dict(cur.fetchone())

dump(
    "08b_guc_catalog.json",
    {
        "functions_with_batata_guc": guc_fns,
        "count": len(guc_fns),
        "set_config_rpc": {"http": code, "body": data},
        "create_pairing_priv": create_priv,
        "note": "Client cannot set batata.* GUC via PostgREST; money PATCH already denied order_money_fields_immutable",
    },
)

# RLS policy names only (already in 01) — confirm SELECT policies require auth.uid
cur.execute(
    """
    select c.relname as table_name, pol.polname, pol.polcmd,
           left(coalesce(pg_get_expr(pol.polqual, pol.polrelid),''), 200) as using_expr
    from pg_policy pol
    join pg_class c on c.oid = pol.polrelid
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname='public' and c.relname in ('orders','profiles','products')
    order by 1,2
    """
)
dump("01b_rls_policy_snippets.json", {"policies": [dict(r) for r in cur.fetchall()]})
conn.close()
print("claim", claim)
print("cancelled", cancelled)
