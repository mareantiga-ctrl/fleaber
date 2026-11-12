"""243-C7 Subagente B — checkout, Stripe states, idempotency (cego)."""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(__file__).resolve().parents[1] / "PROVAS" / "B"


def fndef(cur, name: str) -> str:
    cur.execute(
        """
        select pg_get_functiondef(p.oid)
        from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and p.proname=%s
        order by p.oid desc limit 1
        """,
        (name,),
    )
    row = cur.fetchone()
    return row[0] if row else ""


def grants(cur, name: str):
    cur.execute(
        """
        select grantee from information_schema.routine_privileges
        where routine_schema='public' and routine_name=%s and privilege_type='EXECUTE'
        """,
        (name,),
    )
    return sorted({r[0] for r in cur.fetchall()})


def priv(cur, role: str, name: str):
    cur.execute(
        """
        select has_function_privilege(%s, p.oid, 'EXECUTE')
        from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and p.proname=%s
        order by p.oid desc limit 1
        """,
        (role, name),
    )
    row = cur.fetchone()
    return bool(row[0]) if row else None


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    conn, where = connect()
    cur = conn.cursor()
    out: dict = {"domain": "B", "host": where}

    # Attempt status distribution + stuck
    cur.execute(
        """
        select coalesce(status,'null'), count(*),
          count(*) filter (where expires_at < now()) as expired,
          count(*) filter (
            where nullif(trim(coalesce(stripe_payment_intent_id,'')),'') is null
          ) as no_pi,
          count(*) filter (
            where nullif(trim(coalesce(stripe_checkout_session_id,'')),'') is null
          ) as no_cs
        from public.commerce_checkout_attempts
        group by 1 order by 2 desc
        """
    )
    out["attempt_status"] = [
        {
            "status": r[0],
            "n": r[1],
            "expired": r[2],
            "no_pi": r[3],
            "no_cs": r[4],
        }
        for r in cur.fetchall()
    ]

    # Expire function gates
    expire_name = None
    for cand in (
        "batata_expire_stale_commerce_checkouts",
        "batata_commerce_expire_stale_checkouts",
    ):
        if fndef(cur, cand):
            expire_name = cand
            break
    if expire_name:
        body = fndef(cur, expire_name)
        out["expire"] = {
            "name": expire_name,
            "grants": grants(cur, expire_name),
            "priv_auth": priv(cur, "authenticated", expire_name),
            "priv_anon": priv(cur, "anon", expire_name),
            "service_gate": "service_role" in body[:500],
            "mentions_cs_": "cs_" in body,
            "mentions_orders": "orders" in body and "stripe_checkout" in body,
            "snip": body[:900],
        }
        Path(OUT / f"def_{expire_name}.sql").write_text(body, encoding="utf-8")

    # Verified ops + LIVE/TEST separation markers
    for name in (
        "batata_stripe_record_verified_op",
        "batata_stripe_has_verified_op",
        "batata_settle_live_tip_from_stripe",
    ):
        body = fndef(cur, name)
        out[f"fn_{name}"] = {
            "grants": grants(cur, name),
            "priv_auth": priv(cur, "authenticated", name),
            "priv_anon": priv(cur, "anon", name),
            "mentions_live": "live" in (body or "").lower()
            and ("sk_live" in (body or "") or "livemode" in (body or "").lower()
                 or "mode" in (body or "").lower()),
            "service_gate": "service_role" in (body or "")[:600],
            "len": len(body or ""),
        }

    # Duplicate sessions / PIs across orders
    cur.execute(
        """
        select left(stripe_checkout_session_id, 28), count(*)
        from public.orders
        where nullif(trim(stripe_checkout_session_id),'') is not null
        group by 1 having count(*) > 1
        order by 2 desc limit 15
        """
    )
    out["dup_cs"] = [{"cs": r[0], "n": r[1]} for r in cur.fetchall()]

    # payment_processing expired without PI — zombie risk
    cur.execute(
        """
        select count(*), min(created_at), max(created_at)
        from public.commerce_checkout_attempts
        where status = 'payment_processing'
          and expires_at < now()
          and nullif(trim(coalesce(stripe_payment_intent_id,'')),'') is null
        """
    )
    r = cur.fetchone()
    out["zombies_processing_no_pi"] = {
        "n": r[0],
        "oldest": str(r[1]),
        "newest": str(r[2]),
    }

    # Idempotency key uniqueness on attempts
    cur.execute(
        """
        select client_idempotency_key, count(*)
        from public.commerce_checkout_attempts
        where nullif(trim(client_idempotency_key),'') is not null
        group by 1 having count(*) > 1
        limit 10
        """
    )
    out["dup_idempotency"] = [{"key": (r[0] or "")[:40], "n": r[1]} for r in cur.fetchall()]

    # pago without stripe ids
    cur.execute(
        """
        select count(*)
        from public.orders
        where lower(coalesce(status,'')) in ('pago','enviado','entregue','concluido')
          and coalesce(amount_paid_cents,0) > 0
          and nullif(trim(coalesce(stripe_payment_intent_id,'')),'') is null
          and nullif(trim(coalesce(stripe_checkout_session_id,'')),'') is null
          and lower(coalesce(payment_method,'')) like '%stripe%'
        """
    )
    out["pago_stripe_method_no_ids"] = cur.fetchone()[0]

    cur.execute(
        """
        select left(id::text,8), status, payment_method, amount_paid_cents,
               stripe_payment_intent_id is not null as has_pi,
               stripe_checkout_session_id is not null as has_cs
        from public.orders
        where coalesce(amount_paid_cents,0) > 0
        order by created_at desc nulls last
        limit 15
        """
    )
    out["recent_paid_stripe_fields"] = [
        {
            "oid": r[0],
            "status": r[1],
            "method": r[2],
            "paid": r[3],
            "has_pi": r[4],
            "has_cs": r[5],
        }
        for r in cur.fetchall()
    ]

    # Attempt bind guard
    bind = fndef(cur, "batata_payment_attempts_guard_order_bind")
    if not bind:
        cur.execute(
            """
            select p.proname from pg_proc p
            join pg_namespace n on n.oid=p.pronamespace
            where n.nspname='public' and p.proname ilike '%attempt%bind%'
            order by 1 limit 10
            """
        )
        out["bind_candidates"] = [r[0] for r in cur.fetchall()]
    else:
        out["attempt_bind"] = {"len": len(bind), "snip": bind[:500]}

    path = OUT / "probe_B.json"
    path.write_text(json.dumps(out, indent=2, ensure_ascii=False, default=str), encoding="utf-8")
    print(json.dumps(out, indent=2, ensure_ascii=False, default=str)[:9000])
    conn.close()


if __name__ == "__main__":
    main()
