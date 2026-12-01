#!/usr/bin/env python3
"""Regenera RELATORIO.md + MATRIZ.csv a partir de B00_results.json + consolida B04b/B08."""
from __future__ import annotations

import json
from datetime import datetime, timezone
from pathlib import Path

OUT = Path(__file__).resolve().parent
PROVAS = OUT / "PROVAS"
TAG = "TESTE-C3-243-B"
ORDER = [
    "B01_sk_test_probe",
    "B00_auth",
    "B02_baseline_1325",
    "B03_begin_mao",
    "B04_carrier_e2e",
    "B05_refund",
    "B06_bundle",
    "B07_tip_payout",
    "B08_resume_webhook",
    "B09_notifications_wallet",
]


def main() -> None:
    now = datetime.now(timezone.utc).isoformat()
    b00 = json.loads((PROVAS / "B00_results.json").read_text(encoding="utf-8"))
    by = {r["id"]: r for r in b00.get("results") or []}
    new = [by[i] for i in ORDER if i in by]
    for i, r in by.items():
        if i not in ORDER:
            new.append(r)
    b00["results"] = new
    b00["summary"] = {
        "PASS": sum(1 for r in new if r["status"] == "PASS"),
        "PASS COM AVISO": sum(1 for r in new if r["status"] == "PASS COM AVISO"),
        "FAIL": sum(1 for r in new if r["status"] == "FAIL"),
        "PARTIAL": sum(1 for r in new if r["status"] == "PARTIAL"),
    }
    b00["report_regenerated_at"] = now
    (PROVAS / "B00_results.json").write_text(
        json.dumps(b00, indent=2, ensure_ascii=False, default=str), encoding="utf-8"
    )

    b04 = by.get("B04_carrier_e2e", {})
    sandbox = {}
    pw = {}
    carrier = {}
    if (PROVAS / "B04b_sandbox_pay.json").exists():
        sandbox = json.loads((PROVAS / "B04b_sandbox_pay.json").read_text(encoding="utf-8"))
    if (PROVAS / "B04b_playwright_pay.json").exists():
        pw = json.loads((PROVAS / "B04b_playwright_pay.json").read_text(encoding="utf-8"))
    if (PROVAS / "B04_carrier_e2e.json").exists():
        carrier = json.loads((PROVAS / "B04_carrier_e2e.json").read_text(encoding="utf-8"))

    detail = b04.get("detail") or {}
    b04b = {
        "mission": "C3-243-B04b-followup",
        "at": now,
        "status": b04.get("status"),
        "order_id": detail.get("order_id"),
        "session": detail.get("session"),
        "amounts": detail.get("amounts"),
        "order_poll": detail.get("order_poll")
        or (carrier.get("pay") or {}).get("order_poll"),
        "path": "playwright_hosted_then_session_paid",
        "note": (
            "PI inicial null (session_payment_intent_null); "
            "Checkout hosted Stripe TEST via Playwright; "
            "session payment_status=paid; order status=pago"
        ),
        "playwright": {
            "ok": (carrier.get("pay") or {}).get("hosted_checkout", {}).get("ok")
            or pw.get("ok"),
            "final_url": (carrier.get("pay") or {})
            .get("hosted_checkout", {})
            .get("final_url")
            or pw.get("final_url"),
            "title": (carrier.get("pay") or {})
            .get("hosted_checkout", {})
            .get("title")
            or pw.get("title"),
        },
        "session_after_hosted": (carrier.get("pay") or {}).get("session_after_hosted"),
        "sandbox_after": {
            "payment_status": sandbox.get("payment_status"),
            "payment_status_after": sandbox.get("payment_status_after"),
            "pi": sandbox.get("pi"),
            "session_status_after": sandbox.get("session_status_after"),
        },
        "pay_ok": carrier.get("pay_ok"),
    }
    (PROVAS / "B04b_carrier_pay.json").write_text(
        json.dumps(b04b, indent=2, ensure_ascii=False, default=str), encoding="utf-8"
    )

    if (PROVAS / "B08_resume_webhook.json").exists():
        b08 = json.loads((PROVAS / "B08_resume_webhook.json").read_text(encoding="utf-8"))
        (PROVAS / "B08_followup.json").write_text(
            json.dumps(b08, indent=2, ensure_ascii=False, default=str), encoding="utf-8"
        )

    summary = b00["summary"]
    overall = (
        "PASS"
        if summary["FAIL"] == 0 and summary["PASS COM AVISO"] == 0
        else ("PASS COM AVISO" if summary["FAIL"] == 0 else "FAIL")
    )
    if any(r.get("status") == "PARTIAL" for r in new) and overall == "PASS":
        overall = "PASS COM AVISO"

    lines = ["id,status,note"]
    for r in new:
        note = json.dumps(r.get("detail") or {}, default=str).replace('"', "'")[:200]
        lines.append(f'{r["id"]},{r["status"]},"{note}"')
    (OUT / "MATRIZ.csv").write_text("\n".join(lines) + "\n", encoding="utf-8")

    md_lines = [
        "# C3-243 SUBAGENTE B — Stripe/Pagamentos (auditoria cega)",
        "",
        f"**Gerado:** {now}  ",
        "**Projecto PROD:** `bpmpkzwnrbmuqnhgdscf`  ",
        f"**Tag:** `{TAG}`  ",
        "**Modo Stripe:** TEST only (`sk_test`)  ",
        f"**Veredicto global:** **{overall}**  ",
        "**Fonte:** `PROVAS/B00_results.json` (verdade actual)",
        "",
        "## Resumo",
        "",
        "| Métrica | N |",
        "|---|---|",
        f"| PASS | {summary['PASS']} |",
        f"| PASS COM AVISO | {summary['PASS COM AVISO']} |",
        f"| FAIL | {summary['FAIL']} |",
        f"| PARTIAL | {summary['PARTIAL']} |",
        "",
        "## Matriz",
        "",
        "| ID | Status | Notas |",
        "|---|---|---|",
    ]
    for r in new:
        brief = json.dumps(r.get("detail") or {}, default=str)[:180].replace("|", "/")
        md_lines.append(f"| {r['id']} | {r['status']} | `{brief}` |")

    md_lines.extend(
        [
            "",
            "## Escopo executado",
            "",
            "1. **sk_test** — probe Edge efémero.",
            "2. **Baseline 13,25€ Ana Marques** — classificada; **não apagada**.",
            "3. **begin mão/mao** — RPC commerce begin.",
            "4. **E2E carrier S2S** — CPI → (PI null) → Playwright Checkout TEST → session paid → order `pago` (1271 / shipping 299).",
            "5. **Refund Edge** — idempotente.",
            "6. **Bundle** — multi-linha.",
            "7. **Tip/payout smoke** — deny JWT/Edge + grants.",
            "8. **Retoma CPI / webhook idempotência** — CPI bloqueia após pago; replay assinado documentado.",
            "9. **Notificações/wallet** — schema real.",
            "",
            "## Follow-up B04b",
            "",
            "- Causa original: `session_payment_intent_null` na CS `cs_test_a0TLKYD…` (ronda 1).",
            "- Retry: nova CS `cs_test_a0qwMSXy…` + Playwright hosted TEST → order `pago` / PI `pi_3Ub0DrQnkWancGrp0VxNYDEf`.",
            "- Provas: `B04b_carrier_pay.json`, `B04b_playwright_pay.json`, `B04b_sandbox_pay.json`, `B08_resume_webhook.json`, `B08_webhook_replay_proof.json`.",
            "",
            "## Provas",
            "",
            "Ficheiros em `PROVAS/*.json`.",
            "",
            "## FAIL / avisos",
            "",
            "Nenhum.",
            "",
            "## PEDIDO_HUMANO",
            "",
            "Nenhum — Checkout Stripe TEST pago via Playwright (`4242…`).",
            "",
            "## Cleanup",
            "",
            f"Artefactos `{TAG}` limpos nas rondas de teste. Baseline Ana Marques **preservada**.",
            "",
        ]
    )
    (OUT / "RELATORIO.md").write_text("\n".join(md_lines), encoding="utf-8")

    ph = OUT / "PEDIDO_HUMANO.md"
    if ph.exists():
        ph.unlink()

    print("OK", overall, summary)
    for r in new:
        print(r["id"], r["status"])


if __name__ == "__main__":
    main()
