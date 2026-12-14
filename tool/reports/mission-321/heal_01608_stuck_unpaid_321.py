#!/usr/bin/env python3
"""LM-01608 — ops-cancel stuck unpaid pendente/reserva >2d (no Stripe money).

RPC batata_commerce_cancel_unpaid_order requires auth.uid(); CredMan uses
direct status update for orphan unpaid rows only (amount_paid=0, no PI).
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect  # noqa: E402


def main() -> int:
    dry = "--dry-run" in sys.argv
    conn, where = connect()
    out: dict = {"where": where, "dry": dry}
    try:
        with conn.cursor() as cur:
            cur.execute(
                """
                select o.id, o.status, o.product_id, o.quantity, o.created_at,
                       public.batata_order_status_holds_product_qty(o.status) as holds
                from public.orders o
                where lower(trim(coalesce(o.status,''))) in (
                  'reserva_pendente','reservado','pendente','aguarda_pagamento'
                )
                  and o.created_at < now() - interval '2 days'
                  and coalesce(o.amount_paid_cents,0)=0
                  and o.stripe_payment_intent_id is null
                  and o.stripe_checkout_session_id is null
                order by o.created_at
                limit 50
                """
            )
            rows = cur.fetchall()
            out["candidates"] = [
                {
                    "id": r[0],
                    "status": r[1],
                    "product_id": r[2],
                    "qty": r[3],
                    "created_at": str(r[4]),
                    "holds": bool(r[5]),
                }
                for r in rows
            ]
            ids = [r[0] for r in rows]
            if not dry and ids:
                cur.execute(
                    """
                    update public.orders
                    set status = 'cancelado'
                    where id = any(%s::uuid[])
                      and coalesce(amount_paid_cents,0)=0
                      and stripe_payment_intent_id is null
                      and stripe_checkout_session_id is null
                      and lower(trim(coalesce(status,''))) in (
                        'reserva_pendente','reservado','pendente','aguarda_pagamento'
                      )
                    returning id, status
                    """,
                    (ids,),
                )
                out["updated"] = [{"id": r[0], "status": r[1]} for r in cur.fetchall()]
            cur.execute(
                """
                select count(*) from public.orders
                where lower(trim(coalesce(status,''))) in (
                  'reserva_pendente','reservado','pendente','aguarda_pagamento'
                )
                  and created_at < now() - interval '2 days'
                  and coalesce(amount_paid_cents,0)=0
                  and stripe_payment_intent_id is null
                  and stripe_checkout_session_id is null
                """
            )
            out["stuck_unpaid_after"] = cur.fetchone()[0]
            cur.execute(
                """
                select count(*) from public.products p
                where p.list_on_marketplace is true
                  and coalesce(p.quantity,0) > 0
                  and coalesce(p.is_sold,false)=false
                  and coalesce(p.is_draft,false)=false
                  and public.batata_product_held_qty(p.id, null, null) >= coalesce(p.quantity,0)
                """
            )
            out["listed_fully_held_after"] = cur.fetchone()[0]
    finally:
        conn.close()

    dest = ROOT / "tool/reports/mission-321/provas/lm01608_heal_321.json"
    dest.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
    print(json.dumps(out, indent=2, default=str))
    return 0 if out.get("stuck_unpaid_after", 1) == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
