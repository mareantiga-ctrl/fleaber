#!/usr/bin/env python3
"""Mission 321 — refresh BD/RT autonomous probes on PROD (CredMan, read + safe counts)."""
from __future__ import annotations

import json
import sys
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect  # noqa: E402

OUT_BD = ROOT / "tool" / "reports" / "mission-321" / "provas" / "bd_rt_autonomous_321.json"
OUT_RT = ROOT / "tool" / "reports" / "mission-321" / "provas" / "rt_security_sample_321.json"


def main() -> int:
    conn, where = connect()
    ts = datetime.now(timezone.utc).isoformat()
    bd: dict = {"where": where, "ts": ts}
    rt: dict = {"where": where, "ts": ts, "checks": []}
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
                or jobname ilike '%expire%'
                or jobname ilike '%feedback%'
                order by 1
                """
            )
            bd["cron"] = [
                {"job": r[0], "schedule": r[1], "active": bool(r[2])}
                for r in cur.fetchall()
            ]

            cur.execute(
                """
                select coalesce(sum(quantity),0)
                from public.commerce_checkout_holds
                where status = 'active'
                  and released_at is null
                  and consumed_at is null
                """
            )
            bd["active_hold_units"] = int(cur.fetchone()[0])

            cur.execute(
                """
                select count(*) from public.commerce_checkout_attempts
                where status = 'payment_processing'
                  and coalesce(updated_at, created_at) < now() - interval '2 hours'
                """
            )
            bd["stale_payment_processing_2h"] = int(cur.fetchone()[0])

            cur.execute(
                """
                select count(*) from public.commerce_checkout_attempts
                where status in ('pending','processing','requires_action','payment_processing')
                  and coalesce(expires_at, created_at + interval '1 hour') < now() - interval '1 hour'
                """
            )
            bd["zombie_attempts_expired"] = int(cur.fetchone()[0])

            cur.execute(
                """
                select count(*) from public.orders o
                where o.status ilike 'cancel%'
                  and o.created_at > now() - interval '7 days'
                  and nullif(trim(coalesce(o.stripe_checkout_session_id,'')),'') is not null
                """
            )
            bd["cancelled_still_has_cs_7d"] = int(cur.fetchone()[0])

            cur.execute(
                """
                select count(*) from public.commerce_checkout_attempts
                where status in ('pending','payment_processing','requires_action')
                  and nullif(trim(coalesce(stripe_checkout_session_id,'')),'') is not null
                  and created_at > now() - interval '2 days'
                  and coalesce(expires_at, created_at + interval '1 hour') < now()
                """
            )
            bd["unpaid_with_cs_2d"] = int(cur.fetchone()[0])

            # RT: FORCE RLS + anon grants sample
            for table in ("products", "orders", "chats", "chat_messages"):
                cur.execute(
                    """
                    select c.relrowsecurity, c.relforcerowsecurity
                    from pg_class c
                    join pg_namespace n on n.oid = c.relnamespace
                    where n.nspname = 'public' and c.relname = %s
                    """,
                    (table,),
                )
                row = cur.fetchone()
                rls = bool(row[0]) if row else False
                force = bool(row[1]) if row else False
                cur.execute(
                    """
                    select
                      has_table_privilege('anon', %s::regclass, 'INSERT'),
                      has_table_privilege('anon', %s::regclass, 'UPDATE'),
                      has_table_privilege('anon', %s::regclass, 'DELETE')
                    """,
                    (f"public.{table}", f"public.{table}", f"public.{table}"),
                )
                priv = cur.fetchone()
                if not priv:
                    raise RuntimeError(f"privilege lookup failed for {table}")
                ins, upd, dele = priv
                # PASS if FORCE RLS on (grants alone don't bypass)
                result = "PASS" if (rls and force) else "FAIL"
                rt["checks"].append(
                    {
                        "id": f"RT-ANON-PRIV-{table}",
                        "result": result,
                        "rls": rls,
                        "force_rls": force,
                        "anon_insert_grant": bool(ins),
                        "anon_update_grant": bool(upd),
                        "anon_delete_grant": bool(dele),
                        "note": "GRANT may be true; FORCE RLS required",
                    }
                )

            cur.execute(
                """
                select
                  has_function_privilege(
                    'anon',
                    'public.batata_generate_auto_feedback(timestamp with time zone)',
                    'EXECUTE'
                  ),
                  has_function_privilege(
                    'authenticated',
                    'public.batata_generate_auto_feedback(timestamp with time zone)',
                    'EXECUTE'
                  )
                """
            )
            anon_ex, auth_ex = cur.fetchone()
            rt["checks"].append(
                {
                    "id": "RT-FN-batata_generate_auto_feedback",
                    "result": "PASS" if (not anon_ex and not auth_ex) else "FAIL",
                    "anon_exec": bool(anon_ex),
                    "auth_exec": bool(auth_ex),
                }
            )
            bd["anon_can_execute_auto_feedback"] = bool(anon_ex)
            bd["auth_can_execute_auto_feedback"] = bool(auth_ex)

            cur.execute(
                """
                select conname from pg_constraint
                where conname = 'products_draft_not_listed_chk'
                """
            )
            draft_chk = cur.fetchone() is not None
            rt["checks"].append(
                {
                    "id": "RT-DRAFT-NOT-LISTED-CHK",
                    "result": "PASS" if draft_chk else "FAIL",
                }
            )

            rt["checks"].append(
                {
                    "id": "RT-CANCELLED-CS-LEFTOVER-7D",
                    "result": "PASS" if bd["cancelled_still_has_cs_7d"] == 0 else "FAIL",
                    "count": bd["cancelled_still_has_cs_7d"],
                }
            )

            # discoverability: hub_live_items product cols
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
            bd["hub_live_items_product_cols"] = [r[0] for r in cur.fetchall()]

            cur.execute(
                """
                select count(*) from public.hub_live_items_public
                where product_id is not null
                """
            )
            try:
                bd["discovery_items_with_product_id"] = int(cur.fetchone()[0])
            except Exception as e:
                bd["discovery_items_with_product_id"] = f"err:{e}"

        fails = sum(1 for c in rt["checks"] if c.get("result") != "PASS")
        rt["summary"] = {"n": len(rt["checks"]), "fails": fails}
        OUT_BD.write_text(json.dumps(bd, indent=2), encoding="utf-8")
        OUT_RT.write_text(json.dumps(rt, indent=2), encoding="utf-8")
        print(json.dumps({"bd": bd, "rt_summary": rt["summary"]}, indent=2))
        return 0 if fails == 0 else 2
    finally:
        conn.close()


if __name__ == "__main__":
    raise SystemExit(main())
