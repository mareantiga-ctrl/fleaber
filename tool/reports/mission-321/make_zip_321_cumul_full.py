#!/usr/bin/env python3
"""Cumulative ZIP since Mission 321 C1 kickoff + SHA256 sidecar + refresh 321-C1-E01.zip."""
from __future__ import annotations

import hashlib
import json
import shutil
import zipfile
from datetime import datetime
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
ZDIR = ROOT / "00-fleahub-zips"
REPORT = ROOT / "tool" / "reports" / "mission-321"
PROVAS = REPORT / "provas"
STAMP = datetime.now().strftime("%Y%m%d_%H%M%S")  # Europe/Lisbon machine-local
OUT = ZDIR / f"321-C1-E01.1-cumul-full-owner-{STAMP}.zip"
CUMUL = ZDIR / "321-C1-E01.zip"
README = ZDIR / "README.md"

remainder = json.loads(
    (PROVAS / "honest_remainder_sweep_321.json").read_text(encoding="utf-8")
)
counts = {
    "open_c1": remainder.get("open_c1_count", 0),
    "owner_defer": remainder.get("owner_defer_count", 0),
    "owner_assist_retest": remainder.get("owner_assist_retest_count", 0),
    "claimed": remainder.get("ids_claimed_count", 0),
}

md_must = [
    "OWNER_DEFER_PLAIN_PT_321.md",
    "OWNER_DEFER_LIST_321.md",
    "OWNER_C3_HANDOFF_321_C1_E01.md",
    "CHECKPOINT_321_C1_E01.md",
    "GOAL_REQUIREMENTS_AUDIT_321.md",
    "INTEGRITY_MANIFEST.md",
    "IDS_REPARADOS_321_C1_E01.md",
    "E373_REMAINING_AFTER_321.md",
    "E373_LM_CLASSIFICATION_321.md",
    "E373_LM_CLASSIFICATION_321.json",
    "TRIAGE_E373_ESTRUTURAL.md",
]

scripts = [
    "build_apk_321_e01.ps1",
    "build_publish_hub_321_e01.ps1",
    "rebuild_honest_remainder_321.py",
    "probe_goal_bd_rt_321.py",
    "make_zip_321_cumul_full.py",
]


def skip_rel(rel: str) -> bool:
    if rel.startswith("_zip_stage"):
        return True
    if rel.startswith("ovh_publish_stage"):
        return True
    if "__pycache__" in rel or rel.endswith(".pyc"):
        return True
    return False


added: list[str] = []
with zipfile.ZipFile(OUT, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as z:
    for name in md_must:
        p = REPORT / name
        if p.exists():
            arc = f"mission-321/{name}"
            z.write(p, arc)
            added.append(arc)

    for name in scripts:
        p = REPORT / name
        if p.exists():
            arc = f"mission-321/{name}"
            z.write(p, arc)
            added.append(arc)

    for p in PROVAS.rglob("*"):
        if not p.is_file():
            continue
        rel = p.relative_to(REPORT).as_posix()
        if skip_rel(rel):
            continue
        arc = f"mission-321/{rel}"
        z.write(p, arc)
        added.append(arc)

    # classification extract (small, useful)
    extract = REPORT / "_e373_extract"
    if extract.exists():
        for p in extract.rglob("*"):
            if not p.is_file():
                continue
            rel = p.relative_to(REPORT).as_posix()
            if skip_rel(rel):
                continue
            # skip huge binary noise
            if p.suffix.lower() in {".apk", ".tgz", ".zip"} and p.stat().st_size > 5_000_000:
                continue
            arc = f"mission-321/{rel}"
            z.write(p, arc)
            added.append(arc)

    mig_dir = ROOT / "supabase" / "migrations"
    for p in sorted(mig_dir.glob("20261214*_c1_321_*.sql")):
        arc = f"migrations/{p.name}"
        z.write(p, arc)
        added.append(arc)
    for p in sorted(mig_dir.glob("2026121414*.sql")):
        if any(k in p.name for k in ("quarantine", "pg_net", "c1_321")):
            arc = f"migrations/{p.name}"
            if arc not in added:
                z.write(p, arc)
                added.append(arc)

    inv = {
        "mission": "321-C1-E01",
        "title": "Cumulativo desde kickoff Missão 321 C1 pós-E373",
        "ts_europe_lisbon": STAMP,
        "bake_tip": "43b19f09",
        "counts": counts,
        "goal_complete": False,
        "c3_handoff": "DRAFT_NOT_ACTIVATED",
        "nogo": True,
        "owner_gated": {
            "owner_defer": counts["owner_defer"],
            "owner_assist_retest": counts["owner_assist_retest"],
            "ack_required": True,
            "c1_executable_open": counts["open_c1"],
        },
        "file_count": len(added),
        "includes_sample": added[:80],
    }
    z.writestr(
        "README_ZIP.txt",
        (
            "Mission 321 C1 — ZIP cumulativo desde kickoff\n"
            f"stamp={STAMP} Europe/Lisbon\n"
            f"open_c1={counts['open_c1']} owner_defer={counts['owner_defer']} "
            f"assist_retest={counts['owner_assist_retest']} claimed={counts['claimed']}\n"
            "goal_complete=false · NO-GO · C3 DRAFT not activated\n"
            "Owner: OWNER_DEFER_PLAIN_PT_321.md + OWNER_DEFER_LIST_321.md + "
            "OWNER_C3_HANDOFF_321_C1_E01.md (DRAFT)\n"
            "Remaining pendencies are Owner-gated — not C1-executable code fixes.\n"
        ),
    )
    z.writestr("INVENTORY.json", json.dumps(inv, indent=2, ensure_ascii=False))

h = hashlib.sha256(OUT.read_bytes()).hexdigest().upper()
(OUT.with_suffix(OUT.suffix + ".sha256")).write_text(f"{h}  {OUT.name}\n", encoding="ascii")
assert hashlib.sha256(OUT.read_bytes()).hexdigest().upper() == h

if CUMUL.exists():
    CUMUL.unlink()
shutil.copy2(OUT, CUMUL)
(CUMUL.with_suffix(CUMUL.suffix + ".sha256")).write_text(
    f"{h}  {CUMUL.name}\n", encoding="ascii"
)

line = (
    f"- `{OUT.name}` — Mission 321 C1 **cumulativo kickoff→agora** "
    f"(Owner defer plain+list+handoff DRAFT + counts open_c1=0/defer=39/assist=2 "
    f"+ provas Hub/App + checkpoint + IDS + APK) · SHA256 {h} · tip bake 43b19f09 · "
    f"NO-GO · no C3 · goal_complete=false · Europe/Lisbon {STAMP}\n"
)
txt = README.read_text(encoding="utf-8") if README.exists() else "# FleaHub ZIPs\n\n"
if OUT.name not in txt:
    README.write_text(line + txt, encoding="utf-8")

print("OUT", OUT)
print("FULL", OUT.resolve())
print("SHA", h)
print("BYTES", OUT.stat().st_size)
print("FILES", len(added))
print("COUNTS", json.dumps(counts))
