#!/usr/bin/env python3
"""PROD autonomous BD/RT checks for Mission 321 clusters."""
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
                select jobname, schedule, active
                from cron.job
                where jobname in (
                  'batata-auto-feedback-48h',
                  'batata_expire_live_reservation_requests'
                )
                order by 1
                """
            )
            out["cron"] = [
                {"job": r[0], "schedule": r[1], "active": r[2]} for r in cur.fetchall()
            ]
            cur.execute(
                """
                select column_name
                from information_schema.columns
                where table_schema='public'
                  and table_name='hub_live_items_public'
                  and column_name in ('product_id','checkout_product_id')
                order by 1
                """
            )
            out["hub_live_items_product_cols"] = [r[0] for r in cur.fetchall()]
            cur.execute(
                """
                select count(*)
                from orders o
                where lower(coalesce(o.status,'')) in (
                  'cancelado','cancelada','cancelled','canceled','cancelado_reembolsado'
                )
                and o.stripe_checkout_session_id is not null
                and o.created_at > now() - interval '7 days'
                """
            )
            out["cancelled_still_has_cs_7d"] = cur.fetchone()[0]
            cur.execute(
                """
                select count(*)
                from orders o
                where lower(coalesce(o.status,'')) in (
                  'reserva_pendente','reservado','pendente','aguarda_confirmacao'
                )
                and o.created_at > now() - interval '2 days'
                and o.stripe_checkout_session_id is not null
                """
            )
            out["unpaid_with_cs_2d"] = cur.fetchone()[0]
            # RT: anon must not execute auto-feedback
            cur.execute(
                """
                select has_function_privilege('anon',
                  'public.batata_generate_auto_feedback(timestamptz)', 'execute')
                """
            )
            out["anon_can_execute_auto_feedback"] = cur.fetchone()[0]
            cur.execute(
                """
                select has_function_privilege('authenticated',
                  'public.batata_generate_auto_feedback(timestamptz)', 'execute')
                """
            )
            out["auth_can_execute_auto_feedback"] = cur.fetchone()[0]
            # products with product_id linked live items (search PDP path)
            cur.execute(
                """
                select count(*)
                from hub_live_items_discovery_public
                where product_id is not null or checkout_product_id is not null
                """
            )
            out["discovery_items_with_product_id"] = cur.fetchone()[0]
    finally:
        conn.close()
    path = ROOT / "tool" / "reports" / "mission-321" / "provas" / "bd_rt_autonomous_321.json"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(out, indent=2, default=str) + "\n", encoding="utf-8")
    print(json.dumps(out, indent=2, default=str))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
