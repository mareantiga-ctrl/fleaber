#!/usr/bin/env python3
"""Honest remainder inventory: E373 POR_REPARAR vs Mission 321 IDS FIXED_CODE."""
from __future__ import annotations

import csv
import json
import re
from collections import Counter
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321")
CSV_PATH = ROOT / "_e373_extract/E373/FAIL_POR_REPARAR_LM.csv"
OWNS_PATH = ROOT / "_e373_extract/E373/01_OWNS/owns_list.json"
IDS_PATH = ROOT / "IDS_REPARADOS_321_C1_E01.md"
OUT = ROOT / "E373_REMAINING_AFTER_321.md"

# Explicit Owner-deferred / assist-only (not C1 code in this goal)
OWNER_DEFER = {
    "DPD real labels / Gerar etiqueta LIVE",
    "PASS FIRME UX retests Owner/C3",
}


def main() -> int:
    ids_md = IDS_PATH.read_text(encoding="utf-8", errors="replace")
    owns_doc = json.loads(OWNS_PATH.read_text(encoding="utf-8"))
    all_owns = sorted(
        set(owns_doc.get("owns", []) + owns_doc.get("owns_por_reparar", []))
    )
    claimed_lms = set(re.findall(r"LM-\d+", ids_md))
    claimed_owns = set(re.findall(r"OWN-E86-[A-Z0-9-]+", ids_md))

    rows: list[dict] = []
    with CSV_PATH.open(encoding="utf-8", newline="") as f:
        rows = list(csv.DictReader(f))

    by_mod = Counter(r.get("modulo", "?") for r in rows)
    # LMs that look like pure revalidation (no code claim needed yet)
    reval = [
        r
        for r in rows
        if "necessidade_revalidacao=SIM" in (r.get("fundamentacao") or "")
        and "FAIL_ATUAL" not in (r.get("fundamentacao") or "")
        and (r.get("estado") or "") in ("PARTIAL", "REVERT_E166", "PENDENTE", "")
    ]
    fail_atual = [
        r for r in rows if "FAIL_ATUAL" in (r.get("fundamentacao") or "")
        or (r.get("estado") or "").upper() == "FAIL"
    ]

    lines: list[str] = []
    lines.append("# E373 remaining after Mission 321 C1 (honest)\n\n")
    lines.append(
        f"- Source: `309-C3-E373-MASTER-POS-320C1.zip` → "
        f"`FAIL_POR_REPARAR_LM.csv` rows: **{len(rows)}**\n"
    )
    lines.append(f"- OWNs in E373 owns_list: **{len(all_owns)}**\n")
    lines.append(
        f"- OWNs with FIXED_CODE mention in `IDS_REPARADOS_321_C1_E01.md`: "
        f"**{len(claimed_owns)}**\n"
    )
    lines.append(
        f"- LMs mentioned in IDS: **{len(claimed_lms)}** "
        f"(IDS is OWN/cluster-oriented — most of {len(rows)} LMs still "
        f"POR_REPARAR until Owner/C3 PASS FIRME or explicit FIXED_CODE+map)\n\n"
    )
    lines.append("## Gate\n\n")
    lines.append("- **NO-GO** · Stripe TEST · DPD OFF · PROD\n")
    lines.append(
        "- **Do not hand to C3** until E373 POR_REPARAR code work is exhausted "
        "(Owner-deferred exceptions only).\n"
    )
    lines.append(
        "- **PASS FIRME** still Owner/C3 after FIXED_CODE complete.\n\n"
    )

    lines.append("## OWNs (E373 list)\n\n")
    for o in all_owns:
        if o in claimed_owns or o in ids_md:
            lines.append(f"- `{o}` — FIXED_CODE claimed in IDS (≠ PASS FIRME)\n")
        else:
            lines.append(f"- `{o}` — **NOT yet in IDS / still open for C1**\n")

    lines.append("\n## POR_REPARAR LM by modulo (E373 CSV still open)\n\n")
    for k, v in by_mod.most_common():
        lines.append(f"- {k}: {v}\n")

    lines.append(
        f"\n## Classification snapshot\n\n"
        f"- Rows with FAIL_ATUAL / estado FAIL: **{len(fail_atual)}** "
        f"(priority code/BD)\n"
        f"- Rows mainly `necessidade_revalidacao=SIM` without FAIL_ATUAL: "
        f"**{len(reval)}** (often Owner retest after FIXED_CODE clusters)\n"
        f"- Owner-deferred this goal: DPD real labels; PASS FIRME package\n\n"
    )

    lines.append("## FAIL_ATUAL sample (first 40 ids)\n\n")
    for r in fail_atual[:40]:
        lines.append(
            f"- `{r.get('lm_seq')}` · {r.get('modulo')} · "
            f"{(r.get('funcionalidade') or '')[:80]}\n"
        )

    lines.append(
        "\n## Next C1 executable (not Owner-assist)\n\n"
        "1. Exhaust OWN/FILA items still missing FIXED_CODE proof\n"
        "2. Stripe cancel/orphan session LMs (00683 cluster) if code gaps remain\n"
        "3. Security residual LMs not covered by LM-01179 batches\n"
        "4. Small UX FILA (notif, search, gravado sold) verify code+shot\n"
        "5. Keep ZIP/IDS honest — never claim PASS FIRME\n"
    )

    OUT.write_text("".join(lines), encoding="utf-8")
    print(f"rows={len(rows)} owns={len(all_owns)} claimed_owns={len(claimed_owns)}")
    print(f"fail_atual={len(fail_atual)} revalish={len(reval)}")
    print(f"wrote {OUT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
