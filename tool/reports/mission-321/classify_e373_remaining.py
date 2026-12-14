#!/usr/bin/env python3
"""Classify E373 POR_REPARAR LMs into code-executable vs Owner-only vs deferred."""
from __future__ import annotations

import csv
import json
import re
from collections import defaultdict
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321")
CSV_PATH = ROOT / "_e373_extract/E373/FAIL_POR_REPARAR_LM.csv"
IDS_PATH = ROOT / "IDS_REPARADOS_321_C1_E01.md"
OUT = ROOT / "E373_LM_CLASSIFICATION_321.json"
OUT_MD = ROOT / "E373_LM_CLASSIFICATION_321.md"

OWNER_DEFER_PAT = re.compile(
    r"dpd.*(label|etiqueta|gerar)|etiqueta\s*real|LIVE\s*DPD|dpd_create",
    re.I,
)
OWNER_ASSIST_PAT = re.compile(
    r"necessidade_revalidacao=SIM|retest|revalid|Owner|PASS_FIRME|manual|"
    r"telem[oó]vel|screenshot Owner|ciclo cancel",
    re.I,
)
CODE_HINT = re.compile(
    r"404|RLS|grant|REVOKE|FORCE|RPC|expire|orphan|underpay|resume|"
    r"stripe-success|stripe-cancel|/g/pay|robots|sitemap|health|cookie|"
    r"legal|filtros|favorit|rascunho|morada|sort|notif|gravado|"
    r"product_offers|self-accept|held_qty|checkout",
    re.I,
)


def bucket(row: dict) -> str:
    blob = " ".join(
        str(row.get(k) or "")
        for k in (
            "modulo",
            "funcionalidade",
            "subfuncionalidade",
            "descricao",
            "fundamentacao",
            "estado",
        )
    )
    if OWNER_DEFER_PAT.search(blob) and "DPD OFF" not in blob:
        # legacy DPD pricing with flags OFF is often still code/config checkable
        if re.search(r"legacy\s*3\.49|rates/home flags OFF", blob, re.I):
            return "owner_defer_dpd"
        if re.search(r"gerar etiqueta|label LIVE|etiqueta real", blob, re.I):
            return "owner_defer_dpd"
    if re.search(r"FAIL_ATUAL|estado.: FAIL|\bFAIL\b", blob) and CODE_HINT.search(
        blob
    ):
        return "code_priority"
    if CODE_HINT.search(blob) and "necessidade_revalidacao=SIM" not in blob:
        return "code_candidate"
    if OWNER_ASSIST_PAT.search(blob) and not CODE_HINT.search(blob):
        return "owner_assist_retest"
    if "necessidade_revalidacao=SIM" in blob:
        return "owner_assist_retest"
    return "needs_triage"


def main() -> int:
    ids = IDS_PATH.read_text(encoding="utf-8", errors="replace")
    claimed = set(re.findall(r"LM-\d+", ids)) | set(
        re.findall(r"[A-Z0-9-]{6,}", ids)
    )
    rows = list(csv.DictReader(CSV_PATH.open(encoding="utf-8-sig", newline="")))
    groups: dict[str, list[dict]] = defaultdict(list)
    for r in rows:
        b = bucket(r)
        lid = r.get("lm_seq") or r.get("id_permanente") or "?"
        groups[b].append(
            {
                "id": lid,
                "perm": r.get("id_permanente"),
                "modulo": r.get("modulo"),
                "func": (r.get("funcionalidade") or "")[:100],
                "estado": r.get("estado"),
                "in_ids": bool(
                    (r.get("lm_seq") and r.get("lm_seq") in ids)
                    or (r.get("id_permanente") and r.get("id_permanente") in ids)
                ),
            }
        )

    summary = {k: len(v) for k, v in sorted(groups.items(), key=lambda x: -len(x[1]))}
    payload = {"summary": summary, "groups": groups, "total": len(rows)}
    OUT.write_text(json.dumps(payload, indent=2, ensure_ascii=False), encoding="utf-8")

    lines = [
        "# E373 LM classification — Mission 321\n\n",
        f"Total POR_REPARAR rows: **{len(rows)}**\n\n",
        "## Summary\n\n",
    ]
    for k, n in summary.items():
        lines.append(f"- `{k}`: {n}\n")
    lines.append("\n## code_priority (fix next)\n\n")
    for item in groups.get("code_priority", []):
        lines.append(
            f"- `{item['id']}` · {item['modulo']} · {item['func']} · "
            f"in_IDS={item['in_ids']}\n"
        )
    lines.append("\n## code_candidate (sample 40)\n\n")
    for item in groups.get("code_candidate", [])[:40]:
        lines.append(
            f"- `{item['id']}` · {item['modulo']} · {item['func']}\n"
        )
    lines.append("\n## owner_defer_dpd\n\n")
    for item in groups.get("owner_defer_dpd", []):
        lines.append(f"- `{item['id']}` · {item['func']}\n")
    lines.append(
        "\n## owner_assist_retest\n\n"
        f"Count: {len(groups.get('owner_assist_retest', []))} "
        "(Owner/C3 after FIXED_CODE)\n"
    )
    lines.append(
        f"\n## needs_triage\n\nCount: {len(groups.get('needs_triage', []))}\n"
    )
    OUT_MD.write_text("".join(lines), encoding="utf-8")
    print(json.dumps(summary, indent=2))
    print("wrote", OUT_MD)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
