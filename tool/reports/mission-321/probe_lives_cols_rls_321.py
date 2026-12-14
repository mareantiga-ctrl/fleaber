#!/usr/bin/env python3
"""LM-01461 — lives columns, grants, policies; whether sensitive cols leak to anon."""
from __future__ import annotations

import json
import sys
import urllib.error
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\lives_cols_rls_321.json"
)

conn, where = connect()
cur = conn.cursor()
cur.execute(
    """
    select column_name from information_schema.columns
    where table_schema='public' and table_name='lives'
    order by ordinal_position
    """
)
cols = [r[0] for r in cur.fetchall()]
sensitive = [
    c
    for c in cols
    if any(
        k in c.lower()
        for k in (
            "key",
            "secret",
            "token",
            "mux",
            "livekit",
            "room",
            "ingress",
            "egress",
            "password",
            "rtmp",
            "whip",
        )
    )
]
cur.execute(
    """
    select grantee, privilege_type
    from information_schema.role_table_grants
    where table_schema='public' and table_name='lives'
      and grantee in ('anon','authenticated','PUBLIC')
    order by 1,2
    """
)
table_grants = [{"g": r[0], "p": r[1]} for r in cur.fetchall()]
cur.execute(
    """
    select grantee, column_name, privilege_type
    from information_schema.column_privileges
    where table_schema='public' and table_name='lives'
      and grantee='anon'
      and column_name = any(%s)
    order by 2,3
    """,
    (sensitive or ["id"],),
)
col_grants = [{"col": r[1], "priv": r[2]} for r in cur.fetchall()]
cur.execute(
    """
    select polname, polcmd, polroles::regrole[], pg_get_expr(polqual, polrelid)
    from pg_policy where polrelid='public.lives'::regclass order by 1
    """
)
# polroles array rendering broken earlier — use oid vector text
cur.execute(
    """
    select polname, polcmd,
           array(select rolname from pg_roles where oid = any(polroles)) as roles,
           pg_get_expr(polqual, polrelid) as qual
    from pg_policy where polrelid='public.lives'::regclass order by 1
    """
)
policies = [
    {"name": r[0], "cmd": r[1], "roles": list(r[2] or []), "qual": r[3]}
    for r in cur.fetchall()
]
# views for hub discovery
cur.execute(
    """
    select table_name from information_schema.views
    where table_schema='public'
      and (table_name ilike '%live%' or table_name ilike '%hub%')
    order by 1
    """
)
views = [r[0] for r in cur.fetchall()]
conn.close()

env = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\live_ops_production.env")
anon = None
for line in env.read_text(encoding="utf-8").splitlines():
    if line.strip().startswith("SUPABASE_ANON_KEY"):
        anon = line.split("=", 1)[1].strip().strip('"').strip("'")
        break
base = "https://bpmpkzwnrbmuqnhgdscf.supabase.co"


def get(select: str):
    req = urllib.request.Request(
        f"{base}/rest/v1/lives?select={select}&limit=3",
        headers={
            "apikey": anon,
            "Authorization": f"Bearer {anon}",
            "Accept": "application/json",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            body = json.loads(resp.read().decode())
            return {"status": resp.status, "body": body}
    except urllib.error.HTTPError as e:
        b = e.read().decode("utf-8", errors="replace")
        try:
            jb = json.loads(b)
        except Exception:
            jb = b[:300]
        return {"status": e.code, "body": jb}


rest = {}
for label, sel in [
    ("safe", "id,status,is_active,title,started_at,ended_at"),
    ("seller", "id,seller_id"),
    ("keys_if_exist", ",".join(sensitive[:8]) if sensitive else "id"),
]:
    rest[label] = get(sel)

out = {
    "where": where,
    "n_cols": len(cols),
    "sensitive_cols": sensitive,
    "table_grants": table_grants,
    "anon_sensitive_col_grants": col_grants,
    "policies": policies,
    "views": views,
    "rest": rest,
}
OUT.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
print(json.dumps(out, indent=2, default=str)[:5500])
