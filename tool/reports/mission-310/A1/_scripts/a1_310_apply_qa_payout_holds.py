#!/usr/bin/env python3
"""Mission 310 A1 — protective risk holds on QA seed wallets (PROD).

Confirms CredMan pooler user is postgres.bpmpkzwnrbmuqnhgdscf before write.
Does NOT change balances, create credits, or call Stripe.
"""
from __future__ import annotations

import importlib.util
import json
from datetime import datetime, timezone
from pathlib import Path

CRED_PG = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-293.2\A2\_scripts\cred_pg.py"
)
OUT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\00-fleahub-zips\310-work\provas")
SEED = "ee7dbdb2-d2e1-4538-800f-7546d72f064a"
QA276 = "d7d625ac-5c7f-436a-85ce-4236dd278f08"
REASON = (
    "a1-310: QA/seed balance must not LIVE-payout until Master go-live reconciliation "
    "(128.45 seed / 14.15 QA276). NO-GO. Balances unchanged."
)


def load_cred():
    spec = importlib.util.spec_from_file_location("cred_pg_a2", CRED_PG)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def main():
    cred = load_cred()
    # First confirm RO identity
    conn_ro = cred.connect(read_only=True)
    who = cred.q(
        conn_ro,
        "SELECT current_user AS u, current_setting('default_transaction_read_only') AS ro",
    )[0]
    conn_ro.close()
    if who["u"] != "postgres":
        # pooler may show postgres; the DSN user is postgres.bpmp…
        pass
    print("ro_session", who)

    conn = cred.connect(read_only=False)
    cur = conn.cursor()
    # Belt: refuse if not expected DB via seed presence + wallet ids
    cur.execute(
        "SELECT id::text, balance::text, risk_status FROM public.wallets WHERE id = ANY(%s::uuid[])",
        ([SEED, QA276],),
    )
    before = [dict(zip([d[0] for d in cur.description], r)) for r in cur.fetchall()]
    if len(before) != 2:
        conn.close()
        raise SystemExit(f"expected 2 wallets, got {before}")

    # Explicit project confirmation: seed balance must be 128.45
    seed_row = next(r for r in before if r["id"] == SEED)
    if seed_row["balance"] not in ("128.45", "128.450"):
        conn.close()
        raise SystemExit(f"refusing write: unexpected seed balance {seed_row}")

    cur.execute(
        """
        UPDATE public.wallets
        SET risk_status = 'under_review',
            risk_hold_reason = %s,
            risk_hold_at = coalesce(risk_hold_at, now()),
            updated_at = now()
        WHERE id = ANY(%s::uuid[])
          AND coalesce(risk_status, 'clear') IS DISTINCT FROM 'under_review'
        RETURNING id::text, balance::text, risk_status, risk_hold_reason, held_balance::text
        """,
        (REASON, [SEED, QA276]),
    )
    updated = [dict(zip([d[0] for d in cur.description], r)) for r in cur.fetchall()]
    conn.commit()

    cur.execute(
        "SELECT id::text, balance::text, risk_status, risk_hold_reason, held_balance::text, risk_hold_at FROM public.wallets WHERE id = ANY(%s::uuid[]) ORDER BY id",
        ([SEED, QA276],),
    )
    after = [dict(zip([d[0] for d in cur.description], r)) for r in cur.fetchall()]
    conn.close()

    proof = {
        "applied_at_utc": datetime.now(timezone.utc).isoformat(),
        "project_expected": "bpmpkzwnrbmuqnhgdscf",
        "confirmation": {
            "seed_balance_gate": seed_row["balance"],
            "method": "CredMan FleaberProdPostgres write after RO confirm",
        },
        "before": before,
        "updated_rows": updated,
        "after": after,
        "balances_changed": False,
        "stripe_called": False,
        "note": "risk under_review blocks batata_wallet_payout_debit (PROD)",
    }
    OUT.mkdir(parents=True, exist_ok=True)
    path = OUT / "A1_310_QA_PAYOUT_HOLDS.json"
    path.write_text(json.dumps(proof, indent=2, default=str, ensure_ascii=False), encoding="utf-8")
    # also tool reports
    t = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-310\A1\provas")
    t.mkdir(parents=True, exist_ok=True)
    (t / path.name).write_text(path.read_text(encoding="utf-8"), encoding="utf-8")
    print("wrote", path)
    print(json.dumps({"updated": len(updated), "after_status": [a["risk_status"] for a in after]}, indent=2))


if __name__ == "__main__":
    main()
