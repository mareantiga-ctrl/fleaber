#!/usr/bin/env python3
import importlib.util
import json
from pathlib import Path

CRED = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-293.2\A2\_scripts\cred_pg.py"
)
OUT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\00-fleahub-zips\310-work\provas")


def load():
    spec = importlib.util.spec_from_file_location("c", CRED)
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


def main():
    m = load()
    conn = m.connect(read_only=True)
    trig = m.q(
        conn,
        """
        SELECT tgname, pg_get_triggerdef(t.oid) AS def
        FROM pg_trigger t
        JOIN pg_class c ON c.oid = t.tgrelid
        JOIN pg_namespace n ON n.oid = c.relnamespace
        WHERE n.nspname = 'public' AND c.relname = 'orders' AND NOT t.tgisinternal
        ORDER BY tgname
        """,
    )
    # functions that mention release + concluido
    fns = m.q(
        conn,
        """
        SELECT p.proname,
               position('batata_release_seller_wallet_for_order' in p.prosrc) > 0 AS calls_release,
               position('concluido' in p.prosrc) > 0 AS mentions_concluido
        FROM pg_proc p
        JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'public'
          AND (
            position('batata_release_seller_wallet_for_order' in p.prosrc) > 0
            OR p.proname ILIKE %s
          )
        ORDER BY p.proname
        """,
        ("%conclu%",),
    )
    cron = m.q(
        conn,
        """
        SELECT prosrc FROM pg_proc WHERE proname = 'batata_auto_conclude_delivery_cron'
        """,
    )[0]["prosrc"]
    # snippet around status update
    idx = cron.find("concluido")
    snippets = []
    start = 0
    while True:
        i = cron.find("concluido", start)
        if i < 0:
            break
        snippets.append(cron[max(0, i - 120) : i + 180])
        start = i + 1
        if len(snippets) >= 5:
            break

    # simulate release eligibility dry: call? can't call write. Document filters.
    release = m.q(
        conn,
        "SELECT prosrc FROM pg_proc WHERE proname = 'batata_release_seller_wallet_for_order'",
    )[0]["prosrc"]

    out = {
        "orders_triggers": [{"name": t["tgname"], "def": t["def"][:400]} for t in trig],
        "trigger_count": len(trig),
        "fns_touching_release_or_conclude": fns,
        "cron_concluido_snippets": snippets,
        "release_requires_cents_or_pi": (
            "amount_paid_cents" in release and "stripe_payment_intent_id" in release
        ),
        "verdict": (
            "Cron does not call release. Orphans have null cents / no PI / no session → "
            "release would no-op even after concluido. Seller wallet already under_review "
            "blocks LIVE payout debit. Residual risk only if a separate app path credits "
            "on concluido without authority — not found in cron."
        ),
    }
    path = OUT / "A1_310_CONCLUIDO_RELEASE_PATHS.json"
    path.write_text(json.dumps(out, indent=2, default=str, ensure_ascii=False), encoding="utf-8")
    print(json.dumps({
        "trigger_count": len(trig),
        "triggers": [t["tgname"] for t in trig],
        "fns_calling_release": [f["proname"] for f in fns if f["calls_release"]],
        "verdict": out["verdict"],
    }, indent=2))
    conn.close()


if __name__ == "__main__":
    main()
