#!/usr/bin/env python3
"""LM-01382 — redact anon JWTs in historical Hub main.dart.js archives under tool/reports.

Does not touch live OVH. Publishable anon keys only — still hygiene so archives
do not retain rotation-sensitive tokens. Staging project refs left as text markers
but JWT payloads replaced.
"""
from __future__ import annotations

import json
import re
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
REPORTS = ROOT / "tool" / "reports"
JWT = re.compile(r"eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+")
REPL = "REDACTED_ANON_JWT.REDACTED.REDACTED"


def main() -> int:
    changed = []
    scanned = 0
    for p in REPORTS.rglob("main.dart.js"):
        # Prefer Hub/FTP/publish archives; skip tiny stubs
        if p.stat().st_size < 100_000:
            continue
        scanned += 1
        raw = p.read_bytes()
        try:
            text = raw.decode("utf-8")
        except UnicodeDecodeError:
            text = raw.decode("utf-8", "ignore")
        n = len(JWT.findall(text))
        if n == 0:
            continue
        new = JWT.sub(REPL, text)
        p.write_text(new, encoding="utf-8", newline="")
        changed.append({"path": str(p.relative_to(ROOT)).replace("\\", "/"), "jwts": n})

    out = {
        "scanned_main_dart_js": scanned,
        "redacted_files": len(changed),
        "files": changed[:80],
        "truncated": len(changed) > 80,
    }
    dest = ROOT / "tool/reports/mission-321/provas/hub_archive_jwt_redact_321.json"
    dest.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(json.dumps({"scanned": scanned, "redacted_files": len(changed)}, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
