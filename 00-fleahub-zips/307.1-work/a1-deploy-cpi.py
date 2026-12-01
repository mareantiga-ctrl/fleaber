#!/usr/bin/env python3
"""A1-307.1: redeploy create-payment-intent (CredMan Supabase CLI token)."""
from __future__ import annotations

import os
import subprocess
import sys
from pathlib import Path

sys.path.insert(
    0,
    str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-292.2\_scripts")),
)
from cred_helpers import credman  # noqa: E402

REPO = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
REF = "bpmpkzwnrbmuqnhgdscf"
OUT = REPO / "00-fleahub-zips" / "307.1-work" / "provas"
OUT.mkdir(parents=True, exist_ok=True)


def main() -> None:
    tok = credman("Supabase CLI:supabase", utf8=True)
    if not tok:
        raise SystemExit("no CredMan Supabase CLI:supabase token")
    env = os.environ.copy()
    env["SUPABASE_ACCESS_TOKEN"] = tok
    cmd = [
        "npx",
        "--yes",
        "supabase",
        "functions",
        "deploy",
        "create-payment-intent",
        "--project-ref",
        REF,
        "--yes",
    ]
    print("DEPLOY", " ".join(cmd))
    log_path = OUT / "A1_CPI_DEPLOY.log"
    with log_path.open("w", encoding="utf-8") as log:
        r = subprocess.run(
            cmd,
            cwd=str(REPO),
            env=env,
            shell=True,
            text=True,
            capture_output=True,
        )
        log.write(r.stdout or "")
        log.write("\n---stderr---\n")
        log.write(r.stderr or "")
        log.write(f"\nexit={r.returncode}\n")
    print((r.stdout or "")[-800:])
    if r.stderr:
        print("STDERR_TAIL", (r.stderr or "")[-400:])
    if r.returncode != 0:
        raise SystemExit(r.returncode)
    print("CPI_DEPLOY_OK")
    (OUT / "A1_CPI_DEPLOY_OK.txt").write_text("ok\n", encoding="utf-8")


if __name__ == "__main__":
    main()
