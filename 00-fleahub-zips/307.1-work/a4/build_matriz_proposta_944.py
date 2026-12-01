#!/usr/bin/env python3
"""A4-307.1: build proposed MATRIZ 944 = 927 + 17 mission-301 novas. Does not write docs/data/."""
from __future__ import annotations

import csv
import json
from collections import Counter
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
MATRIZ = ROOT / "docs/cobertura-fleaber/data/MATRIZ_MESTRA_FLEABER.csv"
NOVAS = ROOT / "tool/reports/mission-301/A4/provas/fase4_overlay_novas.json"
OUT = ROOT / "00-fleahub-zips/307.1-work"
OUT.mkdir(parents=True, exist_ok=True)
(OUT / "a4").mkdir(exist_ok=True)

with MATRIZ.open(encoding="utf-8-sig", newline="") as f:
    rows = list(csv.DictReader(f))
cols = list(rows[0].keys())
ids = {r["verificacao_id"] for r in rows}
novas = json.loads(NOVAS.read_text(encoding="utf-8"))

estado_map = {
    "PASS_301": "PASS_ATUAL",
    "PASS_COM_OBS": "PASS_PROVISORIO",
    "PASS_COM_AVISO": "PASS_PROVISORIO",
    "FAIL_301": "FAIL_ATUAL",
    "PENDENTE_DECISAO": "ADIADO_POR_DECISÃO_DO_PROPRIETÁRIO",
}

added = []
for n in novas:
    vid = n["id"]
    if vid in ids:
        continue
    classe = n.get("classe") or "FAIL_ATUAL"
    estado = estado_map.get(classe, "FAIL_ATUAL")
    nota = (n.get("nota") or vid).replace("\n", " ")
    row = {c: "" for c in cols}
    row.update(
        {
            "verificacao_id": vid,
            "funcionalidade_id": n.get("fn") or f"FN-{vid}",
            "area": n.get("area") or "301_novo",
            "funcionalidade_nome": nota[:120],
            "cenario": nota,
            "prioridade": n.get("sev") or "P1",
            "impacto": classe,
            "estado": estado,
            "versao_testada": "3001",
            "missao_ultima": "301",
            "data_ultima": "2026-11-30",
            "prova": n.get("prova") or "",
            "localizacao_prova": n.get("prova") or "tool/reports/mission-301/",
            "subagente": "A4-301",
            "plataforma": "multi",
            "necessidade_revalidacao": (
                "SIM"
                if estado.startswith("FAIL")
                or "ADIADO" in estado
                or estado == "PASS_PROVISORIO"
                else "NAO"
            ),
            "origem": "mission-301 novas (fase4_overlay_novas.json)",
            "notas": (
                f"Ingestão proposta 307.1 A4 — classe_301={classe}. "
                "Denominador 927+17=944. Sem rubber-stamp. data/ não alterado (C3 consolida)."
            ),
        }
    )
    rows.append(row)
    added.append({"id": vid, "classe": classe, "estado": estado, "prova": n.get("prova")})
    ids.add(vid)

out_csv = OUT / "MATRIZ_MESTRA_PROPOSTA_944.csv"
with out_csv.open("w", encoding="utf-8", newline="") as f:
    w = csv.DictWriter(f, fieldnames=cols)
    w.writeheader()
    w.writerows(rows)

c = Counter(r["estado"] for r in rows)
pass_pleno = c.get("PASS_ATUAL", 0) + c.get("PASS_VALIDO", 0)
summary = {
    "at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "mission": "307.1",
    "agent": "A4",
    "data_dir_touched": False,
    "source_base": str(MATRIZ),
    "source_novas": str(NOVAS),
    "base_299_total": 927,
    "novas_301_ingestidas": len(added),
    "total_verificacoes": len(rows),
    "expected_min": 944,
    "match_944": len(rows) == 944,
    "estados": dict(c),
    "PASS_ATUAL": c.get("PASS_ATUAL", 0),
    "PASS_VALIDO": c.get("PASS_VALIDO", 0),
    "PASS_PROVISORIO": c.get("PASS_PROVISORIO", 0),
    "FAIL_ATUAL": c.get("FAIL_ATUAL", 0),
    "PARTIAL": c.get("PARTIAL", 0),
    "BLOCKED": c.get("BLOCKED", 0),
    "ADIADO": c.get("ADIADO_POR_DECISÃO_DO_PROPRIETÁRIO", 0),
    "pass_pleno_count": pass_pleno,
    "pct_aprovacao_comprovada_on_944": round(100.0 * pass_pleno / len(rows), 2) if rows else 0,
    "worklist_119_preserved": True,
    "owner_intervention_numbering": "preserve INTERVENCOES / PAINEL #1–#61; next C3 manual = #60 tips/rifas",
    "next_c3_manual": "#60 tips/rifas em directo",
    "added": added,
    "note": (
        "On-disk PAINEL_SUMMARY.json still stamps mission 299 / 927 — lag. "
        "301 C3 deferred data/ write. 307.1 A4 proposes 944 for pack + C3 consolidate."
    ),
}
(OUT / "PAINEL_SUMMARY_3071.json").write_text(
    json.dumps(summary, ensure_ascii=False, indent=2), encoding="utf-8"
)
print("OK total", len(rows), "added", len(added), "match_944", len(rows) == 944)
print("FAIL", c.get("FAIL_ATUAL"), "PARTIAL", c.get("PARTIAL"), "BLOCKED", c.get("BLOCKED"))
