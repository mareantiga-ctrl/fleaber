#!/usr/bin/env python3
"""LM-01376/01530/01343 — inventory SECDEF + auth/anon EXECUTE; risk-rank service-oriented."""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\auth_execute_rank_321.json"
)

# High-risk name patterns: service/cron/money/admin — authenticated should not call directly
RISK_PATTERNS = [
    r"nuke",
    r"delete_.*account",
    r"anonymize",
    r"pairing",
    r"ps_face",
    r"convert_money",
    r"wallet_.*release",
    r"wallet_.*settle",
    r"record_fleaber_commission",
    r"stripe_.*settle",
    r"expire_stale",
    r"reconcile",
    r"cron",
    r"ops_",
    r"_ops",
    r"admin_",
    r"service_",
    r"internal_",
    r"harness",
    r"e2e_",
    r"fase2_e2e",
    r"destructive",
    r"truncate",
    r"drop_",
    r"grant_",
    r"revoke_",
    r"refund.*system",
    r"system_refund",
    r"liquidate",
    r"tip_credit",
    r"credit_wallet",
    r"debit_wallet",
    r"force_",
    r"backfill",
    r"heal_",
    r"seed_",
    r"qa_",
    r"test_",
    r"cleanup",
    r"gc_",
    r"purge",
    r"wipe",
    r"impersonat",
    r"bypass",
    r"set_role",
    r"set_config",
]

# Keep for authenticated (app RPCs / RLS helpers)
KEEP_AUTH = {
    "batata_is_admin",
    "batata_is_seller",
    "batata_current_user_id",
    "requesting_user_id",
    "batata_sanitize_reservation_notes",
}

conn, where = connect()
cur = conn.cursor()
out = {"where": where}

# Total SECDEF in public
cur.execute(
    """
    select count(*)::int
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.prosecdef
    """
)
out["secdef_public_total"] = cur.fetchone()[0]

# EXECUTE grants to anon / authenticated on SECDEF
cur.execute(
    """
    select
      p.proname,
      pg_get_function_identity_arguments(p.oid) as args,
      p.oid::regprocedure::text as reg,
      has_function_privilege('anon', p.oid, 'EXECUTE') as anon_exec,
      has_function_privilege('authenticated', p.oid, 'EXECUTE') as auth_exec,
      has_function_privilege('service_role', p.oid, 'EXECUTE') as service_exec,
      p.prorettype::regtype::text as ret,
      p.provolatile
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.prosecdef
    order by 1, 2
    """
)
rows = []
for r in cur.fetchall():
    rows.append(
        {
            "name": r[0],
            "args": r[1],
            "reg": r[2],
            "anon": bool(r[3]),
            "auth": bool(r[4]),
            "service": bool(r[5]),
            "ret": r[6],
            "volatile": r[7],  # i=immutable s=stable v=volatile
        }
    )

out["anon_exec_count"] = sum(1 for x in rows if x["anon"])
out["auth_exec_count"] = sum(1 for x in rows if x["auth"])
out["service_only_count"] = sum(
    1 for x in rows if x["service"] and not x["anon"] and not x["auth"]
)

# Trigger-only functions (no direct call needed)
cur.execute(
    """
    select distinct p.proname
    from pg_trigger t
    join pg_proc p on p.oid = t.tgfoid
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and not t.tgisinternal
    """
)
trigger_fns = {r[0] for r in cur.fetchall()}
out["trigger_fn_count"] = len(trigger_fns)

risk_auth = []
risk_anon = []
for x in rows:
    name = x["name"]
    if name in KEEP_AUTH:
        continue
    risky = any(re.search(pat, name, re.I) for pat in RISK_PATTERNS)
    is_trigger = name in trigger_fns
    # also risk: volatile SECDEF with money-ish names already covered;
    # auth EXECUTE on trigger-only is always revoke-worthy
    if x["auth"] and (risky or is_trigger):
        risk_auth.append(
            {
                "name": name,
                "args": x["args"],
                "reg": x["reg"],
                "anon_also": x["anon"],
                "trigger": is_trigger,
                "risky_name": risky,
            }
        )
    if x["anon"] and (risky or is_trigger) and name not in KEEP_AUTH:
        risk_anon.append(
            {
                "name": name,
                "args": x["args"],
                "reg": x["reg"],
                "trigger": is_trigger,
                "risky_name": risky,
            }
        )

out["risk_auth_exec"] = risk_auth
out["risk_anon_exec"] = risk_anon
out["risk_auth_count"] = len(risk_auth)
out["risk_anon_count"] = len(risk_anon)

# Sample money-critical still auth?
money_names = [
    n
    for n in (
        "batata_record_fleaber_commission_on_liquidate",
        "batata_record_fleaber_commission_once",
        "batata_wallet_release",
        "batata_expire_stale_commerce_checkouts",
        "batata_anonymize_account_for_deletion",
    )
]
money_status = {}
for n in money_names:
    hits = [x for x in rows if x["name"] == n]
    money_status[n] = [
        {"args": h["args"], "anon": h["anon"], "auth": h["auth"], "service": h["service"]}
        for h in hits
    ]
out["money_critical_sample"] = money_status

# Top auth SECDEF name prefixes
from collections import Counter

pref = Counter()
for x in rows:
    if not x["auth"]:
        continue
    parts = x["name"].split("_")
    pref["_".join(parts[:2]) if len(parts) >= 2 else x["name"]] += 1
out["auth_prefix_top"] = pref.most_common(25)

OUT.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
summary = {
    "secdef_total": out["secdef_public_total"],
    "anon_exec": out["anon_exec_count"],
    "auth_exec": out["auth_exec_count"],
    "service_only": out["service_only_count"],
    "risk_auth": out["risk_auth_count"],
    "risk_anon": out["risk_anon_count"],
    "risk_auth_sample": risk_auth[:40],
    "money": money_status,
}
print(json.dumps(summary, indent=2, default=str)[:8000])
