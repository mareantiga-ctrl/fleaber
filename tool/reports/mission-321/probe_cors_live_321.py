#!/usr/bin/env python3
"""LM-01462 — live CORS Allow-Origin for allowlisted vs foreign Origin."""
from __future__ import annotations

import json
import urllib.request
from pathlib import Path

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\cors_live_321.json"
)
BASE = "https://bpmpkzwnrbmuqnhgdscf.supabase.co/functions/v1"

FUNCS = [
    "pt-postal-resolve",
    "create-payment-intent",
    "create-live-tip-checkout",
    "auth-recover",
    "dpd-pudo-list",
    "complete-mux-live",
]


def probe(fn: str, origin: str | None) -> dict:
    url = f"{BASE}/{fn}"
    headers = {"Content-Type": "application/json"}
    if origin is not None:
        headers["Origin"] = origin
    req = urllib.request.Request(url, method="OPTIONS", headers=headers, data=b"")
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            return {
                "status": r.status,
                "acao": r.headers.get("Access-Control-Allow-Origin"),
                "vary": r.headers.get("Vary"),
            }
    except Exception as e:
        code = getattr(e, "code", None)
        hdrs = getattr(e, "headers", None)
        return {
            "status": code,
            "acao": hdrs.get("Access-Control-Allow-Origin") if hdrs else None,
            "error": str(e)[:200],
        }


out = {"probes": {}}
for fn in FUNCS:
    out["probes"][fn] = {
        "no_origin": probe(fn, None),
        "fleaber": probe(fn, "https://fleaber.pt"),
        "evil": probe(fn, "https://evil.example.com"),
    }

# Source scan residual hardcoded *
root = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\supabase\functions")
hardcoded = []
for p in root.glob("**/index.ts"):
    text = p.read_text(encoding="utf-8", errors="ignore")
    if 'Access-Control-Allow-Origin": "*"' in text or "Access-Control-Allow-Origin': '*'" in text:
        uses_shared = "buildCorsHeaders" in text
        hardcoded.append(
            {
                "file": str(p.relative_to(root.parent.parent)).replace("\\", "/"),
                "uses_buildCorsHeaders": uses_shared,
            }
        )
out["source_star_literals"] = hardcoded
out["source_star_without_shared"] = [
    h["file"] for h in hardcoded if not h["uses_buildCorsHeaders"]
]

OUT.write_text(json.dumps(out, indent=2), encoding="utf-8")
print(json.dumps(out, indent=2)[:6000])
