#!/usr/bin/env python3
"""LM-01535 / 01536 — webhook ledger uniqueness + settle mismatch refund path proof (code+BD)."""
from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect  # noqa: E402


def main() -> int:
    conn, where = connect()
    out: dict = {"where": where}
    try:
        with conn.cursor() as cur:
            cur.execute(
                """
                select indexname, indexdef
                from pg_indexes
                where schemaname='public'
                  and tablename in ('stripe_webhook_events','stripe_checkout_events')
                order by 1
                """
            )
            out["indexes"] = [{"name": r[0], "def": r[1]} for r in cur.fetchall()]

            cur.execute(
                """
                select column_name from information_schema.columns
                where table_schema='public' and table_name='stripe_webhook_events'
                order by ordinal_position
                """
            )
            out["webhook_cols"] = [r[0] for r in cur.fetchall()]

            cur.execute(
                """
                select column_name from information_schema.columns
                where table_schema='public' and table_name='stripe_checkout_events'
                  and column_name ilike '%event%'
                order by 1
                """
            )
            out["checkout_event_cols"] = [r[0] for r in cur.fetchall()]

            # status column name varies across eras — probe dynamically
            cols = set(out.get("webhook_cols") or [])
            status_col = "status" if "status" in cols else (
                "process_status" if "process_status" in cols else (
                    "processing_status" if "processing_status" in cols else None
                )
            )
            if status_col:
                cur.execute(
                    f"""
                    select {status_col}, count(*)
                    from public.stripe_webhook_events
                    where coalesce(received_at, processed_at, now()) > now() - interval '30 days'
                    group by 1 order by 2 desc
                    """
                )
                out["webhook_status_30d"] = {str(r[0]): r[1] for r in cur.fetchall()}
                cur.execute(
                    f"""
                    select count(*) from public.stripe_webhook_events
                    where {status_col}::text ilike '%error%'
                      and coalesce(received_at, processed_at, now()) > now() - interval '7 days'
                    """
                )
                out["webhook_error_7d"] = cur.fetchone()[0]
            else:
                out["webhook_status_30d"] = None
                out["webhook_error_7d"] = None
                cur.execute("select count(*) from public.stripe_webhook_events")
                out["webhook_rows"] = cur.fetchone()[0]
    finally:
        conn.close()

    # Code markers for settle mismatch refund
    cpi = (ROOT / "supabase/functions/create-payment-intent/index.ts").read_text(
        encoding="utf-8"
    )
    wh = (ROOT / "supabase/functions/stripe-webhook/index.ts").read_text(encoding="utf-8")
    out["code"] = {
        "cpi_refundSettleAmountMismatch": "refundSettleAmountMismatch" in cpi,
        "webhook_ledger_insert": "stripe_webhook_events" in wh and "ledgerRowPresent" in wh,
        "webhook_settled_idempotent": "settled_idempotent" in wh,
        "webhook_unique_event_path": "event_id" in wh or "stripe_event_id" in wh,
    }

    dest = ROOT / "tool/reports/mission-321/provas/webhook_settle_321.json"
    dest.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
    print(json.dumps(out, indent=2, default=str))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
