#!/usr/bin/env python3
"""LM-01226/01241/01243/01375 — inventory verify_jwt=false from repo config + spot-check auth gates."""
from __future__ import annotations

import json
import re
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
CFG = ROOT / "supabase" / "config.toml"
FN_ROOT = ROOT / "supabase" / "functions"
OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\edge_jwt_audit_321.json"
)

text = CFG.read_text(encoding="utf-8")
# Parse [[functions]] / [functions.name] style
entries = []
current = None
for line in text.splitlines():
    m = re.match(r"^\[functions\.([^\]]+)\]", line.strip())
    if m:
        current = {"name": m.group(1), "verify_jwt": None}
        entries.append(current)
        continue
    if current is not None and "verify_jwt" in line:
        current["verify_jwt"] = "true" in line.split("=")[1].lower()

# Also per-fn config.toml
for p in FN_ROOT.glob("*/config.toml"):
    name = p.parent.name
    t = p.read_text(encoding="utf-8")
    vj = None
    for line in t.splitlines():
        if "verify_jwt" in line:
            vj = "true" in line.split("=")[1].lower()
    entries.append({"name": name, "verify_jwt": vj, "source": str(p.relative_to(ROOT))})

# Dedup by name preferring last
by = {}
for e in entries:
    by[e["name"]] = e

false_list = [n for n, e in sorted(by.items()) if e.get("verify_jwt") is False]
true_list = [n for n, e in sorted(by.items()) if e.get("verify_jwt") is True]

# Spot-check: look for service role / cron secret / authorization checks in false ones
spot = {}
for name in false_list:
    idx = FN_ROOT / name / "index.ts"
    if not idx.exists():
        spot[name] = {"exists": False}
        continue
    body = idx.read_text(encoding="utf-8", errors="replace")
    spot[name] = {
        "exists": True,
        "has_service_role": "SERVICE_ROLE" in body or "service_role" in body,
        "has_cron_secret": "CRON_SECRET" in body or "cron_secret" in body or "x-cron" in body.lower(),
        "has_authorization_header": "Authorization" in body or "authorization" in body,
        "has_webhook_secret": "webhook" in body.lower() and ("secret" in body.lower() or "stripe" in body.lower()),
        "lines": len(body.splitlines()),
    }

ungated = [
    n
    for n, s in spot.items()
    if s.get("exists")
    and not (
        s.get("has_service_role")
        or s.get("has_cron_secret")
        or s.get("has_authorization_header")
        or s.get("has_webhook_secret")
    )
]

out = {
    "verify_jwt_false": false_list,
    "verify_jwt_true": true_list,
    "false_count": len(false_list),
    "true_count": len(true_list),
    "spot": spot,
    "possibly_ungated": ungated,
}
OUT.write_text(json.dumps(out, indent=2), encoding="utf-8")
print(json.dumps({k: out[k] for k in ("false_count", "true_count", "verify_jwt_false", "possibly_ungated")}, indent=2))
