#!/usr/bin/env python3
"""
LM-01376 / LM-01530 / LM-01343 — REVOKE authenticated(+anon+public) EXECUTE on:
  1) trigger-only SECDEFs still granted to authenticated
  2) service-oriented ungated SECDEFs (anonymize, wallet reconcile, …)
  3) known money/service family if still client-executable

KEEP authenticated: batata_is_admin, gated admin_*, user self-service revoke_*, pairing create, can_ops.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

CLASSIFY = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\auth_execute_classify_321.json"
)
OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\auth_execute_revoke_apply_321.json"
)

# Exact service-only (no authenticated)
SERVICE_ONLY_NAMES = {
    "batata_anonymize_account_for_deletion",
    "batata_invoke_reconcile_pending_payouts",
    "batata_wallet_payout_list_pending_reconcile",
    "batata_wallet_payout_mark_pending_reconcile",
    "batata_notify_wallet_funds_released",
    "batata_record_fleaber_commission_on_liquidate",
    "batata_record_fleaber_commission_once",
    "batata_expire_stale_commerce_checkouts",
    "batata_debit_wallet_once",
    "batata_clawback_seller_wallet_for_order",
    "batata_wallet_payout_fail_by_transfer_id",
    "staging_nuke_user_data",
    "staging_restore_stock_before_nuke",
    "batata_live_reservation_stripe_convert",
}

KEEP_AUTH = {
    "batata_is_admin",
    "batata_is_seller",
    "batata_current_user_id",
    "requesting_user_id",
    "batata_sanitize_reservation_notes",
    "batata_ps_create_pairing",
    "batata_can_ops_live_item",
    "batata_revoke_private_object",
    "batata_revoke_push_token",
    "batata_revoke_seller_device_token",
    "batata_expire_stale_product_offers",  # gated admin/seller
}

classify = json.loads(CLASSIFY.read_text(encoding="utf-8"))
conn, where = connect()
cur = conn.cursor()
out = {"where": where, "revoked": [], "skipped": [], "errors": []}

# Resolve trigger regs from classify (name only — resolve all overloads)
trigger_names = set()
for reg in classify.get("triggers", []):
    # reg like "foo(integer)" or "foo()"
    name = reg.split("(", 1)[0]
    trigger_names.add(name)

# Build work list: (proname, args)
cur.execute(
    """
    select p.proname, pg_get_function_identity_arguments(p.oid) as args,
           has_function_privilege('authenticated', p.oid, 'EXECUTE') as auth_exec,
           has_function_privilege('anon', p.oid, 'EXECUTE') as anon_exec
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname='public' and p.prosecdef
    order by 1, 2
    """
)
candidates = []
for name, args, auth_exec, anon_exec in cur.fetchall():
    if name in KEEP_AUTH:
        continue
    if name.startswith("batata_admin_") or name.startswith("seller_trade_admin_"):
        continue
    want = False
    reason = ""
    if name in trigger_names and auth_exec:
        want = True
        reason = "trigger"
    elif name in SERVICE_ONLY_NAMES and (auth_exec or anon_exec):
        want = True
        reason = "service_only"
    if want:
        candidates.append({"name": name, "args": args, "reason": reason, "auth": auth_exec, "anon": anon_exec})

out["candidate_count"] = len(candidates)

for c in candidates:
    try:
        cur.execute(
            f"revoke all on function public.{c['name']}({c['args']}) from public, anon, authenticated"
        )
        cur.execute(
            f"grant execute on function public.{c['name']}({c['args']}) to service_role"
        )
        out["revoked"].append(c)
    except Exception as e:
        conn.rollback()
        out["errors"].append({"reg": f"{c['name']}({c['args']})", "error": str(e)})
        # continue with new txn
        continue

conn.commit()

# Re-measure
cur.execute(
    """
    select
      count(*) filter (where p.prosecdef)::int as secdef,
      count(*) filter (
        where p.prosecdef and has_function_privilege('anon', p.oid, 'EXECUTE')
      )::int as anon_exec,
      count(*) filter (
        where p.prosecdef and has_function_privilege('authenticated', p.oid, 'EXECUTE')
      )::int as auth_exec
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname='public'
    """
)
r = cur.fetchone()
out["after"] = {"secdef": r[0], "anon_exec": r[1], "auth_exec": r[2]}

# Verify service-only family
verify = {}
for n in sorted(SERVICE_ONLY_NAMES):
    cur.execute(
        """
        select pg_get_function_identity_arguments(p.oid),
               has_function_privilege('authenticated', p.oid, 'EXECUTE'),
               has_function_privilege('anon', p.oid, 'EXECUTE'),
               has_function_privilege('service_role', p.oid, 'EXECUTE')
        from pg_proc p
        join pg_namespace n on n.oid = p.pronamespace
        where n.nspname='public' and p.proname=%s
        """,
        (n,),
    )
    verify[n] = [
        {"args": a, "auth": bool(au), "anon": bool(an), "service": bool(sv)}
        for a, au, an, sv in cur.fetchall()
    ]
out["verify_service_only"] = verify

# batata_is_admin still executable
cur.execute(
    """
    select has_function_privilege('authenticated', 'public.batata_is_admin()'::regprocedure, 'EXECUTE'),
           has_function_privilege('anon', 'public.batata_is_admin()'::regprocedure, 'EXECUTE')
    """
)
ba = cur.fetchone()
out["batata_is_admin"] = {"auth": bool(ba[0]), "anon": bool(ba[1])}

conn.close()
OUT.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
print(
    json.dumps(
        {
            "candidates": out["candidate_count"],
            "revoked": len(out["revoked"]),
            "errors": len(out["errors"]),
            "after": out["after"],
            "batata_is_admin": out["batata_is_admin"],
            "error_sample": out["errors"][:5],
            "revoked_reasons": {
                "trigger": sum(1 for x in out["revoked"] if x["reason"] == "trigger"),
                "service_only": sum(1 for x in out["revoked"] if x["reason"] == "service_only"),
            },
        },
        indent=2,
    )
)
