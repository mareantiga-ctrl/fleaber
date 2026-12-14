#!/usr/bin/env python3
"""LM-01461 — can bare anon JWT (role=anon) or forged authenticated-without-user read lives?"""
from __future__ import annotations

import json
import urllib.error
import urllib.request
from pathlib import Path

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\lives_rest_roles_321.json"
)
env = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\live_ops_production.env")
anon = None
for line in env.read_text(encoding="utf-8").splitlines():
    if line.strip().startswith("SUPABASE_ANON_KEY"):
        anon = line.split("=", 1)[1].strip().strip('"').strip("'")
        break
base = "https://bpmpkzwnrbmuqnhgdscf.supabase.co"


def get(token: str, path: str):
    req = urllib.request.Request(
        base + path,
        headers={
            "apikey": anon,
            "Authorization": f"Bearer {token}",
            "Accept": "application/json",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            body = json.loads(resp.read().decode())
            return {
                "status": resp.status,
                "n": len(body) if isinstance(body, list) else None,
                "sample": body[:2] if isinstance(body, list) else body,
            }
    except urllib.error.HTTPError as e:
        b = e.read().decode("utf-8", errors="replace")
        try:
            jb = json.loads(b)
        except Exception:
            jb = b[:300]
        return {"status": e.code, "body": jb}


out = {
    "anon_lives_id": get(anon, "/rest/v1/lives?select=id,status,is_active&limit=5"),
    "anon_lives_stream_key": get(
        anon, "/rest/v1/lives?select=id,stream_key,mux_stream_key&limit=3"
    ),
    "anon_live_active": get(
        anon,
        "/rest/v1/lives?select=id,status&is_active=eq.true&limit=10",
    ),
}
OUT.write_text(json.dumps(out, indent=2), encoding="utf-8")
print(json.dumps(out, indent=2)[:4000])
