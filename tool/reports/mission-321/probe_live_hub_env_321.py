#!/usr/bin/env python3
"""LM-01330 — live Hub main.dart.js env refs (staging vs prod)."""
from __future__ import annotations

import json
import re
import urllib.request
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
URL = "https://fleaber.pt/fleahub/main.dart.js"


def main() -> int:
    t = urllib.request.urlopen(URL, timeout=45).read().decode("utf-8", "ignore")
    i = t.find("fxdknzrqjenzqcvnwqqq")
    j = t.find("bpmpkzwnrbmuqnhgdscf")
    # Look for production string near supabase init
    prod_anon = len(
        re.findall(
            r'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9\.[^"]*bpmpkzwnrbmuqnhgdscf[^"]*',
            t,
        )
    )
    stag_anon = len(
        re.findall(
            r'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9\.[^"]*fxdknzrqjenzqcvnwqqq[^"]*',
            t,
        )
    )
    # Common Flutter define embedding
    env_hits = {
        "production_literal": t.count('"production"') + t.count("'production'"),
        "staging_literal": t.count('"staging"') + t.count("'staging'"),
        "staging_ref_count": t.count("fxdknzrqjenzqcvnwqqq"),
        "prod_ref_count": t.count("bpmpkzwnrbmuqnhgdscf"),
        "staging_snippet": t[max(0, i - 60) : i + 100] if i >= 0 else None,
        "prod_snippet": t[max(0, j - 60) : j + 100] if j >= 0 else None,
        "prod_anon_jwt_embeds": prod_anon,
        "staging_anon_jwt_embeds": stag_anon,
        "bytes": len(t),
    }
    dest = ROOT / "tool/reports/mission-321/provas/live_hub_env_321.json"
    dest.write_text(json.dumps(env_hits, indent=2), encoding="utf-8")
    print(json.dumps(env_hits, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
