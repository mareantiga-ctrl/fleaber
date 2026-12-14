#!/usr/bin/env python3
"""Probe LM-01339/01402 checkout_attempt_id FK + quote bind state on PROD."""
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
                select pg_get_constraintdef(c.oid)
                from pg_constraint c
                join pg_class t on t.oid = c.conrelid
                join pg_namespace n on n.oid = t.relnamespace
                where n.nspname = 'public'
                  and t.relname = 'orders'
                  and c.contype = 'f'
                  and pg_get_constraintdef(c.oid) ilike '%checkout_attempt%'
                """
            )
            out["orders_fk"] = [r[0] for r in cur.fetchall()]

            cur.execute(
                """
                select
                  count(*) filter (where checkout_attempt_id is null) as null_attempt,
                  count(*) filter (where checkout_attempt_id is not null) as with_attempt
                from public.orders
                where created_at > now() - interval '14 days'
                """
            )
            row = cur.fetchone()
            out["orders_14d"] = {"null_attempt": row[0], "with_attempt": row[1]}

            cur.execute(
                """
                select count(*)
                from public.orders o
                where o.checkout_attempt_id is not null
                  and not exists (
                    select 1 from public.commerce_checkout_attempts a
                    where a.id = o.checkout_attempt_id
                  )
                """
            )
            out["orphan_attempt_refs"] = cur.fetchone()[0]

            cur.execute(
                """
                select count(*)
                from public.live_bag_shipping_quotes
                where payment_bound_at is not null
                  and checkout_attempt_id is null
                """
            )
            out["quotes_bound_without_attempt"] = cur.fetchone()[0]

            cur.execute(
                """
                select pg_get_functiondef(p.oid)
                from pg_proc p
                join pg_namespace n on n.oid = p.pronamespace
                where n.nspname = 'public'
                  and p.proname = 'batata_live_bag_claim_quote_for_checkout'
                limit 1
                """
            )
            defs = cur.fetchall()
            body = defs[0][0] if defs else ""
            out["claim_requires_attempt"] = (
                "missing_checkout_attempt" in body
                or "p_checkout_attempt_id is null" in body.lower()
            )
            out["claim_coalesce_bind"] = "coalesce(p_checkout_attempt_id" in body

            cur.execute(
                """
                select to_regclass('public.commerce_checkout_attempts') is not null
                """
            )
            out["attempts_table"] = bool(cur.fetchone()[0])
    finally:
        conn.close()

    dest = ROOT / "tool" / "reports" / "mission-321" / "provas" / "checkout_attempt_fk_321.json"
    dest.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(json.dumps(out, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
