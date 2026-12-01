"""243-C7 Subagente D — refunds, chargebacks, wallet, tips, payouts (cego)."""
from __future__ import annotations

import json
import sys
import uuid
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

OUT = Path(__file__).resolve().parents[1] / "PROVAS" / "D"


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
    out: dict = {"domain": "D", "host": where}

    critical = [
        "batata_settle_live_tip_from_stripe",
        "batata_wallet_payout_finish",
        "batata_stripe_record_verified_op",
        "batata_process_partial_refund_dispute",
        "batata_clawback_seller_release_for_dispute",
        "batata_clawback_seller_wallet_for_order",
        "batata_refund_buyer_wallet_for_order",
        "batata_release_seller_wallet_for_order",
        "batata_create_live_tip_pending",
        "batata_send_live_tip_from_wallet",
        "batata_wallet_apply_tip_once",
    ]
    for name in critical:
        body = fndef(cur, name)
        entry = {
            "exists": bool(body),
            "grants": grants(cur, name),
            "priv_auth": priv(cur, "authenticated", name),
            "priv_anon": priv(cur, "anon", name),
            "len": len(body or ""),
        }
        if body:
            entry["service_gate"] = (
                "service_role" in body[:800]
                and ("forbidden" in body.lower() or "42501" in body)
            ) or (
                "is distinct from 'service_role'" in body
            )
            entry["verified_op"] = "verified" in body.lower()
            Path(OUT / f"def_{name}.sql").write_text(body, encoding="utf-8")
        out[f"fn_{name}"] = entry

    # Tip settle behavioral: JWT must fail; fake verified path not attempted (no mint)
    settle = fndef(cur, "batata_settle_live_tip_from_stripe")
    try:
        cur.execute("begin")
        cur.execute("select set_config('request.jwt.claim.role','authenticated',true)")
        cur.execute(
            "select set_config('request.jwt.claim.sub', %s, true)",
            (str(uuid.uuid4()),),
        )
        cur.execute(
            "select public.batata_settle_live_tip_from_stripe(%s::uuid, %s, %s)",
            (str(uuid.uuid4()), "cs_test_243_c7_fake", 100),
        )
        out["tip_settle_jwt"] = {"result": cur.fetchone()[0]}
    except Exception as e:
        out["tip_settle_jwt"] = {"error": str(e).split("\n")[0][:300]}
    finally:
        cur.execute("rollback")

    # Partial refund: client percent ignored?
    pr = fndef(cur, "batata_process_partial_refund_dispute")
    out["partial_refund_logic"] = {
        "uses_seller_offer": "seller_refund_percent" in (pr or ""),
        "client_percent_drives": "v_percent := least(greatest(p_refund_percent" in (pr or ""),
        "requires_stripe_post_ship": "dispute_partial_refund_requires_stripe" in (pr or ""),
    }

    # Payout ledger
    try:
        cur.execute(
            "select coalesce(status,'null'), count(*) from public.wallet_payout_ledger group by 1"
        )
        out["payout_ledger"] = {r[0]: r[1] for r in cur.fetchall()}
    except Exception as e:
        conn.rollback()
        out["payout_ledger"] = {"error": str(e)[:200]}

    # Verified ops kinds
    try:
        cur.execute(
            """
            select op_kind, count(*) from public.batata_stripe_verified_ops
            group by 1 order by 2 desc
            """
        )
        out["verified_ops"] = {r[0]: r[1] for r in cur.fetchall()}
    except Exception as e:
        conn.rollback()
        out["verified_ops"] = {"error": str(e)[:200]}

    # LIVE sticky markers in tip settle / record
    out["live_test_markers"] = {
        "settle_livemode": "livemode" in (settle or "").lower(),
        "settle_sk_live": "sk_live" in (settle or ""),
        "settle_mode": "p_livemode" in (settle or "") or "livemode" in (settle or "").lower(),
    }

    # Obligations
    obl = fndef(cur, "batata_account_has_active_obligations")
    out["obligations"] = {
        "third_party_null": "blocked', null" in (obl or "") or "'blocked', null" in (obl or ""),
        "snip": (obl or "")[:500],
    }

    path = OUT / "probe_D.json"
    path.write_text(json.dumps(out, indent=2, ensure_ascii=False, default=str), encoding="utf-8")
    print(json.dumps(out, indent=2, ensure_ascii=False, default=str)[:10000])
    conn.close()


if __name__ == "__main__":
    main()
