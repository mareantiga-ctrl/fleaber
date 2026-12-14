#!/usr/bin/env python3
"""Classify risk_auth into trigger / admin-gated / service-revoke candidates."""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

RANK = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\auth_execute_rank_321.json"
)
OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\auth_execute_classify_321.json"
)

rank = json.loads(RANK.read_text(encoding="utf-8"))
conn, where = connect()
cur = conn.cursor()

# Keep authenticated: RLS helpers + intentional client RPCs (not triggers)
KEEP_AUTH_EXACT = {
    "batata_is_admin",
    "batata_is_seller",
    "batata_current_user_id",
    "requesting_user_id",
    "batata_sanitize_reservation_notes",
}

# Admin RPCs often called from Hub with JWT — keep if body checks batata_is_admin / auth.uid
ADMIN_PREFIX = re.compile(r"^batata_admin_")

triggers = []
admin_keep = []
admin_revoke = []
service_revoke = []

for item in rank["risk_auth_exec"]:
    name = item["name"]
    if name in KEEP_AUTH_EXACT:
        continue
    if item.get("trigger"):
        triggers.append(item)
        continue

    cur.execute(
        """
        select pg_get_functiondef(p.oid)
        from pg_proc p
        join pg_namespace n on n.oid = p.pronamespace
        where n.nspname='public' and p.proname=%s
          and pg_get_function_identity_arguments(p.oid)=%s
        limit 1
        """,
        (name, item["args"]),
    )
    row = cur.fetchone()
    defn = (row[0] if row else "") or ""
    has_admin = "batata_is_admin" in defn
    has_uid = "auth.uid(" in defn or "auth.uid ()" in defn
    has_service_role = "service_role" in defn or "auth.role()" in defn
    meta = {
        **item,
        "has_admin_gate": has_admin,
        "has_uid_gate": has_uid,
        "mentions_role": has_service_role,
        "def_len": len(defn),
    }

    if ADMIN_PREFIX.match(name):
        if has_admin or has_uid:
            admin_keep.append(meta)
        else:
            admin_revoke.append(meta)
        continue

    # Everything else in risk list → service revoke candidate
    service_revoke.append(meta)

out = {
    "where": where,
    "trigger_revoke_count": len(triggers),
    "admin_keep_count": len(admin_keep),
    "admin_revoke_count": len(admin_revoke),
    "service_revoke_count": len(service_revoke),
    "triggers": [t["reg"] for t in triggers],
    "admin_keep": [{"reg": a["reg"], "admin": a["has_admin_gate"], "uid": a["has_uid_gate"]} for a in admin_keep],
    "admin_revoke": admin_revoke,
    "service_revoke": [
        {"reg": s["reg"], "admin": s["has_admin_gate"], "uid": s["has_uid_gate"]}
        for s in service_revoke
    ],
    "service_revoke_ungated": [
        s["reg"]
        for s in service_revoke
        if not s["has_admin_gate"] and not s["has_uid_gate"]
    ],
}

OUT.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
print(
    json.dumps(
        {
            "triggers": out["trigger_revoke_count"],
            "admin_keep": out["admin_keep_count"],
            "admin_revoke": out["admin_revoke_count"],
            "service_revoke": out["service_revoke_count"],
            "service_ungated": len(out["service_revoke_ungated"]),
            "service_ungated_sample": out["service_revoke_ungated"][:50],
            "admin_revoke": [
                {"reg": a["reg"], "admin": a["has_admin_gate"], "uid": a["has_uid_gate"]}
                for a in admin_revoke
            ],
            "admin_keep_sample": out["admin_keep"][:15],
        },
        indent=2,
    )
)
conn.close()
