#!/usr/bin/env python3
"""LM-01353 — auth email retained after anonymized+banned account."""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\anonymize_email_321.json"
)

conn, where = connect()
cur = conn.cursor()
# Find deletion / anonymize functions
cur.execute(
    """
    select p.proname, pg_get_function_identity_arguments(p.oid)
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public'
      and (
        p.proname ilike '%anonym%'
        or p.proname ilike '%delete%account%'
        or p.proname ilike '%delete_test%'
        or p.proname ilike '%scrub%email%'
        or p.proname ilike '%ban%'
      )
    order by 1
    """
)
fns = [{"name": r[0], "args": r[1]} for r in cur.fetchall()]
out = {"where": where, "fns": fns}

# profiles with deleted/anonymized markers
cur.execute(
    """
    select column_name from information_schema.columns
    where table_schema='public' and table_name='profiles'
      and (
        column_name ilike '%delet%'
        or column_name ilike '%anonym%'
        or column_name ilike '%ban%'
        or column_name ilike '%email%'
      )
    order by 1
    """
)
out["profile_cols"] = [r[0] for r in cur.fetchall()]

# Sample banned auth users still with real email
cur.execute(
    """
    select u.id::text, u.email, u.banned_until::text, u.deleted_at::text,
           u.raw_user_meta_data->>'anonymized' as meta_anon
    from auth.users u
    where u.banned_until is not null
       or u.deleted_at is not null
       or coalesce(u.raw_user_meta_data->>'anonymized','') in ('true','1','yes')
       or coalesce(u.email,'') ilike '%deleted%'
       or coalesce(u.email,'') ilike '%anonym%'
    order by coalesce(u.deleted_at, u.banned_until) desc nulls last
    limit 30
    """
)
rows = []
for r in cur.fetchall():
    email = r[1] or ""
    # redact local part but keep pattern
    if "@" in email:
        local, dom = email.split("@", 1)
        red = local[:2] + "***@" + dom
    else:
        red = email[:6] + "***" if email else None
    looks_real = bool(email) and "deleted" not in email.lower() and "anonym" not in email.lower() and "@" in email
    rows.append(
        {
            "id": r[0],
            "email_redacted": red,
            "banned_until": r[2],
            "deleted_at": r[3],
            "meta_anon": r[4],
            "looks_real_email": looks_real,
        }
    )
out["banned_or_deleted_sample"] = rows
out["n_looks_real_while_banned_deleted"] = sum(1 for x in rows if x["looks_real_email"])

# Dump anonymize function body if exists
for name in ("batata_anonymize_account", "batata_delete_account", "delete_user_account"):
    cur.execute(
        """
        select pg_get_functiondef(p.oid)
        from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and p.proname=%s
        limit 1
        """,
        (name,),
    )
    r = cur.fetchone()
    if r:
        body = r[0]
        out[f"body_{name}"] = {
            "mentions_auth_users": "auth.users" in body,
            "mentions_email": "email" in body.lower(),
            "snippet": [
                ln.strip()
                for ln in body.splitlines()
                if "email" in ln.lower() or "anonym" in ln.lower() or "ban" in ln.lower()
            ][:40],
        }

conn.close()
OUT.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
print(json.dumps({k: out[k] for k in out if not str(k).startswith("body_")}, indent=2, default=str)[:5000])
for k in out:
    if str(k).startswith("body_"):
        print(k, json.dumps(out[k], indent=2)[:1500])
