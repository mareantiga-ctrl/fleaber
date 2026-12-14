#!/usr/bin/env python3
"""Probe next open_c1 cluster: guest purge, auto-feedback cron, grants, pago residuals."""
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
                select jobname, schedule, active, command
                from cron.job
                where jobname ilike '%guest%'
                   or jobname ilike '%feedback%'
                   or jobname ilike '%purge%'
                   or jobname ilike '%expire%'
                order by 1
                """
            )
            out["cron_jobs"] = [
                {"name": r[0], "schedule": r[1], "active": r[2], "command": (r[3] or "")[:180]}
                for r in cur.fetchall()
            ]

            # guest sessions table shape
            cur.execute(
                """
                select to_regclass('public.guest_checkout_sessions')::text,
                       to_regclass('public.guest_sessions')::text
                """
            )
            out["guest_tables"] = cur.fetchone()

            cur.execute(
                """
                select table_name from information_schema.tables
                where table_schema='public' and table_name ilike '%guest%'
                order by 1
                """
            )
            out["guest_table_names"] = [r[0] for r in cur.fetchall()]

            # historical pago without money signals (01351 family)
            cur.execute(
                """
                select count(*)
                from public.orders
                where status in ('pago','enviado','entregue','concluido')
                  and coalesce(amount_paid_cents,0)=0
                  and stripe_payment_intent_id is null
                  and stripe_checkout_session_id is null
                  and coalesce(payment_method,'') = ''
                """
            )
            out["pago_no_money_signals"] = cur.fetchone()[0]

            cur.execute(
                """
                select count(*)
                from public.orders
                where status = 'pago'
                  and stripe_payment_intent_id is null
                  and stripe_checkout_session_id is null
                """
            )
            out["pago_no_stripe"] = cur.fetchone()[0]

            # EXECUTE grants on money SECDEF still to authenticated (sample)
            funcs = [
                "batata_credit_wallet_once",
                "batata_record_buyer_refund_ledger",
                "batata_wallet_payout_debit",
                "batata_live_bag_claim_quote_for_checkout",
            ]
            grants = {}
            for fn in funcs:
                cur.execute(
                    """
                    select
                      has_function_privilege('anon', p.oid, 'EXECUTE') as anon_exec,
                      has_function_privilege('authenticated', p.oid, 'EXECUTE') as auth_exec
                    from pg_proc p
                    join pg_namespace n on n.oid=p.pronamespace
                    where n.nspname='public' and p.proname=%s
                    limit 1
                    """,
                    (fn,),
                )
                row = cur.fetchone()
                grants[fn] = {"anon": bool(row[0]), "authenticated": bool(row[1])} if row else None
            out["sample_exec_grants"] = grants

            cur.execute(
                """
                select count(*) from public.orders
                where status='concluido'
                  and auto_feedback_processed_at is null
                  and created_at < now() - interval '48 hours'
                """
            )
            out["concluido_48h_no_autofeedback"] = cur.fetchone()[0]

            cur.execute(
                """
                select count(*) from public.commerce_guest_sessions
                where revoked_at is null and expires_at < timezone('utc', now())
                """
            )
            out["guest_expired_unrevoked"] = cur.fetchone()[0]

            cur.execute(
                """
                select exists(
                  select 1 from pg_proc p
                  join pg_namespace n on n.oid=p.pronamespace
                  where n.nspname='public'
                    and p.proname='batata_commerce_guest_sessions_purge_expired'
                )
                """
            )
            out["guest_purge_fn"] = bool(cur.fetchone()[0])
    finally:
        conn.close()

    dest = ROOT / "tool/reports/mission-321/provas/open_c1_next_probe_321.json"
    dest.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
    print(json.dumps(out, indent=2, default=str))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
