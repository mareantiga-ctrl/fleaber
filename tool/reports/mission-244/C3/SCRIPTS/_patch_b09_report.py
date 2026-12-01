import json
from datetime import datetime, timezone
from pathlib import Path

OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\243-C3-auditoria-independente\SUBAGENTES\B-STRIPE"
)
PROVAS = OUT / "PROVAS"
report = json.loads((PROVAS / "B00_results.json").read_text(encoding="utf-8"))
b09 = json.loads((PROVAS / "B09_notifications_wallet.json").read_text(encoding="utf-8"))
for r in report["results"]:
    if r.get("id") == "B09_notifications_wallet":
        r["detail"] = {
            "tables": b09.get("tables"),
            "recent_notif_n": len(b09.get("recent_notifications") or []),
            "events_n": len(b09.get("checkout_events") or []),
            "wallets_n": len(b09.get("wallets") or []),
            "updated_after_b04": True,
            "sample_kinds": sorted(
                {
                    n.get("kind")
                    for n in (b09.get("recent_notifications") or [])
                    if n.get("kind")
                }
            ),
        }
        r["at"] = datetime.now(timezone.utc).isoformat()
(PROVAS / "B00_results.json").write_text(
    json.dumps(report, indent=2, ensure_ascii=False, default=str), encoding="utf-8"
)
lines = ["id,status,note"]
for r in report["results"]:
    note = json.dumps(r.get("detail") or {}, default=str).replace('"', "'")[:220]
    lines.append(f"{r['id']},{r['status']},\"{note}\"")
(OUT / "MATRIZ.csv").write_text("\n".join(lines) + "\n", encoding="utf-8")
rel = (OUT / "RELATORIO.md").read_text(encoding="utf-8")
old = (
    "PASS — schema real: `user_notifications.kind`, `wallets.id` (=user), "
    "`wallet_transactions`, `stripe_checkout_events`, `live_tips` existem. "
    "Artefactos pós-compra em `B09_*.json`."
)
new = (
    f"PASS — schema real confirmado; pós-compra: "
    f"{len(b09.get('recent_notifications') or [])} notificações recentes "
    f"(ex. reservation_pending_*), {len(b09.get('checkout_events') or [])} "
    f"stripe_checkout_events, wallets presentes. Ver `B09_notifications_wallet.json`."
)
if old in rel:
    rel = rel.replace(old, new)
    (OUT / "RELATORIO.md").write_text(rel, encoding="utf-8")
print(
    "patched B09",
    next(r["detail"] for r in report["results"] if r["id"] == "B09_notifications_wallet"),
)
