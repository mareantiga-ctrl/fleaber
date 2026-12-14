#!/usr/bin/env python3
"""LM-01608 — ghost stock / stuck reservation probe on PROD."""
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
                select count(*) from public.orders
                where lower(trim(coalesce(status,''))) in ('reserva_pendente','reservado','pendente')
                  and created_at < now() - interval '2 days'
                """
            )
            out["stuck_unpaid_gt_2d"] = cur.fetchone()[0]

            cur.execute(
                """
                select o.id, o.status, o.product_id, o.quantity, o.created_at, o.bundle_id
                from public.orders o
                where lower(trim(coalesce(o.status,''))) in ('reserva_pendente','reservado','pendente')
                  and o.created_at < now() - interval '2 days'
                order by o.created_at
                limit 20
                """
            )
            out["stuck_sample"] = [
                {
                    "id": r[0],
                    "status": r[1],
                    "product_id": r[2],
                    "qty": r[3],
                    "created_at": str(r[4]),
                    "bundle_id": r[5],
                }
                for r in cur.fetchall()
            ]

            cur.execute(
                """
                select count(*) from public.commerce_checkout_holds
                where status='active' and released_at is null
                  and expires_at < now()
                """
            )
            out["expired_active_holds"] = cur.fetchone()[0]

            cur.execute(
                """
                select exists(
                  select 1 from pg_proc p
                  join pg_namespace n on n.oid=p.pronamespace
                  where n.nspname='public'
                    and p.proname='batata_commerce_cancel_unpaid_order'
                )
                """
            )
            out["cancel_unpaid_fn"] = bool(cur.fetchone()[0])

            # products with qty>0 but held >= qty (ghost-ish)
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
            out["listed_fully_held"] = cur.fetchone()[0]
    finally:
        conn.close()

    dest = ROOT / "tool/reports/mission-321/provas/lm01608_ghost_probe_321.json"
    dest.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
    print(json.dumps(out, indent=2, default=str))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
