#!/usr/bin/env python3
"""Cumulative ZIP for Mission 321 C1 E01 residual round + SHA256 sidecar."""
from __future__ import annotations

import hashlib
import zipfile
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
ZDIR = ROOT / "00-fleahub-zips"
REPORT = ROOT / "tool" / "reports" / "mission-321"
STAMP = datetime.now(timezone.utc).strftime("%Y%m%d_%H%M%S")
# Next suffix after 321-C1-E01.zip
OUT = ZDIR / f"321-C1-E01.1-e373-residuals-{STAMP}.zip"
README = ZDIR / "README.md"

include_globs = [
    "IDS_REPARADOS_321_C1_E01.md",
    "E373_REMAINING_AFTER_321.md",
    "E373_LM_CLASSIFICATION_321.md",
    "E373_LM_CLASSIFICATION_321.json",
    "OWNER_C3_HANDOFF_321_C1_E01.md",
    "CHECKPOINT_321_C1_E01.md",
    "INTEGRITY_MANIFEST.md",
    "provas/*.json",
    "provas/*.sql",
    "provas/*.sha256",
]

# Migrations added this round
migs = list(
    (ROOT / "supabase" / "migrations").glob("2026121412*_c1_321_*.sql")
)
migs += list(
    (ROOT / "supabase" / "migrations").glob("20261214115000_c1_321_*.sql")
)

with zipfile.ZipFile(OUT, "w", compression=zipfile.ZIP_DEFLATED) as z:
    for pattern in include_globs:
        for p in REPORT.glob(pattern):
            if p.is_file() and p.suffix != ".apk":
                z.write(p, f"mission-321/{p.relative_to(REPORT).as_posix()}")
    for m in migs:
        z.write(m, f"migrations/{m.name}")
    # dart notif fix
    dart = ROOT / "lib" / "utils" / "fleaber_notifications_inbox.dart"
    if dart.exists():
        z.write(dart, "lib/utils/fleaber_notifications_inbox.dart")
    # short honesty note
    note = (
        f"Mission 321 C1 E01.1 E373 residuals\n"
        f"ts={STAMP}\n"
        f"NO-GO · not C3-ready · goal_complete=false\n"
        f"See E373_REMAINING_AFTER_321.md for honest remainder.\n"
    )
    z.writestr("README_ZIP.txt", note)

h = hashlib.sha256(OUT.read_bytes()).hexdigest().upper()
sidecar = Path(str(OUT) + ".sha256")
sidecar.write_text(f"{h}  {OUT.name}\n", encoding="ascii")
# verify
assert hashlib.sha256(OUT.read_bytes()).hexdigest().upper() == h

line = f"- `{OUT.name}` — 321 C1 E01.1 E373 residual FIXED_CODE proofs (NO-GO, ≠ PASS FIRME) SHA256={h}\n"
if README.exists():
    txt = README.read_text(encoding="utf-8")
    if OUT.name not in txt:
        README.write_text(line + txt, encoding="utf-8")
else:
    README.write_text("# FleaHub ZIPs\n\n" + line, encoding="utf-8")

print(str(OUT))
print(h)
