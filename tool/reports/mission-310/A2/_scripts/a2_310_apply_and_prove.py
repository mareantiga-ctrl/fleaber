#!/usr/bin/env python3
"""A2-310: apply schema-aligned cron/guest fix on PROD; prove idempotent with ROLLBACK.

Does NOT permanently force/mutate existing orders for the proof (tx + ROLLBACK).
Does NOT use test Supabase. CredMan FleaberProdPostgres → bpmp… only.
"""
from __future__ import annotations

import hashlib
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from _db import WORK_PROVAS, connect, confirm_prod, dump, q  # noqa: E402

PATCH = (
    Path(__file__).resolve().parents[1]
    / "patches"
    / "20261202183000_a2_310_auto_conclude_schema_align_batata.sql"
)


def main() -> int:
    sql = PATCH.read_text(encoding="utf-8")
    # Apply DDL (autocommit)
    conn = connect(autocommit=True, read_only=False)
    identity = confirm_prod(conn)
    print("PROD confirmed for apply:", identity["pooler_user_used"], identity["prod_confirmed"])

    before_cron = q(
        conn,
        """
        select pg_get_functiondef(p.oid) as def
        from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and p.proname='batata_auto_conclude_delivery_cron'
        limit 1
        """,
    )[0]["def"]
    before_sha = hashlib.sha256(before_cron.encode()).hexdigest()

    # Schema gate again — refuse inventing columns
    cols = {
        r["column_name"]
        for r in q(
            conn,
            """
            select column_name from information_schema.columns
            where table_schema='public' and table_name='orders'
            """,
        )
    }
    assert "updated_at" not in cols
    assert "delivered_at" not in cols
    assert "shipped_at" in cols and "created_at" in cols and "dpd_delivered_at" in cols

    cur = conn.cursor()
    cur.execute(sql)
    cur.close()
    print("PATCH applied")

    after_cron = q(
        conn,
        """
        select pg_get_functiondef(p.oid) as def
        from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and p.proname='batata_auto_conclude_delivery_cron'
        limit 1
        """,
    )[0]["def"]
    after_guest = q(
        conn,
        """
        select pg_get_functiondef(p.oid) as def
        from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and p.proname='batata_guest_confirm_hand_receipt'
        limit 1
        """,
    )[0]["def"]
    after_sha = hashlib.sha256(after_cron.encode()).hexdigest()
    guest_sha = hashlib.sha256(after_guest.encode()).hexdigest()

    assert "o.updated_at" not in after_cron
    assert not re.search(r"(?<![a-z_])delivered_at(?![a-z_])", after_cron)
    assert "dpd_delivered_at" in after_cron or "shipped_at" in after_cron
    assert not re.search(r"(?<![a-z_])delivered_at(?![a-z_])", after_guest)
    assert "status = 'concluido'" in after_cron

    (WORK_PROVAS / "fn_batata_auto_conclude_delivery_cron_AFTER.sql").write_text(
        after_cron, encoding="utf-8"
    )
    (WORK_PROVAS / "fn_batata_guest_confirm_hand_receipt_AFTER.sql").write_text(
        after_guest, encoding="utf-8"
    )
    Path(__file__).resolve().parents[1].joinpath(
        "provas/fn_batata_auto_conclude_delivery_cron_AFTER.sql"
    ).write_text(after_cron, encoding="utf-8")
    Path(__file__).resolve().parents[1].joinpath(
        "provas/fn_batata_guest_confirm_hand_receipt_AFTER.sql"
    ).write_text(after_guest, encoding="utf-8")

    # Eligible snapshot BEFORE proof (read-only query on same conn)
    eligible = q(
        conn,
        """
        select o.id::text as id, lower(coalesce(o.status,'')) as status,
               left(coalesce(o.shipping_method,''),40) as shipping_method,
               o.created_at::text
        from public.orders o
        where (
            (
              public.batata_shipping_method_is_hand(coalesce(o.shipping_method, ''))
              and lower(coalesce(o.status, '')) = 'enviado'
              and coalesce(o.shipped_at, o.created_at)
                  < timezone('utc', now()) - interval '3 days'
            )
            or (
              lower(coalesce(o.status, '')) = 'entregue'
              and coalesce(o.dpd_delivered_at, o.shipped_at, o.created_at)
                  < timezone('utc', now()) - interval '7 days'
            )
          )
          and o.wallet_release_processed_at is null
          and coalesce(nullif(trim(o.stripe_refund_id), ''), '') = ''
        order by o.created_at
        """,
    )

    # Idempotency proof WITHOUT permanently mutating existing orders:
    # run cron twice inside a transaction, then ROLLBACK.
    conn2 = connect(autocommit=False, read_only=False)
    confirm_prod(conn2)
    cur2 = conn2.cursor()
    try:
        # Snapshot statuses of eligible ids
        ids = [r["id"] for r in eligible]
        before_rows = []
        if ids:
            cur2.execute(
                "select id::text, status from public.orders where id = any(%s::uuid[]) order by created_at",
                (ids,),
            )
            before_rows = [{"id": a, "status": b} for a, b in cur2.fetchall()]

        cur2.execute("select public.batata_auto_conclude_delivery_cron(50)")
        r1 = cur2.fetchone()[0]
        cur2.execute("select public.batata_auto_conclude_delivery_cron(50)")
        r2 = cur2.fetchone()[0]

        mid_rows = []
        if ids:
            cur2.execute(
                "select id::text, status from public.orders where id = any(%s::uuid[]) order by created_at",
                (ids,),
            )
            mid_rows = [{"id": a, "status": b} for a, b in cur2.fetchall()]

        # Third call still 0 while still in tx
        cur2.execute("select public.batata_auto_conclude_delivery_cron(50)")
        r3 = cur2.fetchone()[0]

        conn2.rollback()
        print("ROLLBACK ok — existing orders not permanently forced")

        # Verify restore
        cur2.execute("begin")
        after_rb = []
        if ids:
            cur2.execute(
                "select id::text, status from public.orders where id = any(%s::uuid[]) order by created_at",
                (ids,),
            )
            after_rb = [{"id": a, "status": b} for a, b in cur2.fetchall()]
        conn2.rollback()
    finally:
        conn2.close()

    # Live call with limit 0? No — function clamps to >=1. Instead: call when proving
    # SELECT works (no error) without needing to conclude: already done via tx.
    # Optional: invoke with p_limit=1 in rolled-back tx already covers.

    # Confirm scheduled job still active (unchanged schedule)
    job = q(
        conn,
        """
        select jobid, jobname, schedule, command, active
        from cron.job where jobname='batata_auto_conclude_delivery'
        """,
    )

    # Soft-hold still absent
    soft = q(
        conn,
        """
        select count(*)::int as n from pg_proc p
        join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and pg_get_functiondef(p.oid) ilike '%pending_soft_hold%'
        """,
    )[0]["n"]

    proof = {
        "identity": identity,
        "patch_file": str(PATCH),
        "before_cron_sha256": before_sha,
        "after_cron_sha256": after_sha,
        "after_guest_sha256": guest_sha,
        "schema_gate": {
            "updated_at": False,
            "delivered_at": False,
            "shipped_at": True,
            "dpd_delivered_at": True,
        },
        "eligible_at_proof_time": eligible,
        "idempotency_tx_rollback": {
            "call_1": r1,
            "call_2": r2,
            "call_3": r3,
            "statuses_before": before_rows,
            "statuses_after_calls_before_rollback": mid_rows,
            "statuses_after_rollback": after_rb,
            "permanent_mutate": False,
            "note": "Calls ran in one transaction; ROLLBACK restored prior statuses. No forced eligibility tweaks.",
        },
        "cron_job": job,
        "pending_soft_hold_fn_count": soft,
        "assertions": {
            "cron_no_updated_at": "o.updated_at" not in after_cron,
            "cron_no_bare_delivered_at": not bool(
                re.search(r"(?<![a-z_])delivered_at(?![a-z_])", after_cron)
            ),
            "guest_no_bare_delivered_at": not bool(
                re.search(r"(?<![a-z_])delivered_at(?![a-z_])", after_guest)
            ),
            "second_call_zero_when_first_consumed": (
                isinstance(r1, dict)
                and isinstance(r2, dict)
                and r1.get("ok") is True
                and r2.get("ok") is True
                and int(r2.get("concluded") or 0) == 0
            )
            or (
                # jsonb may come as str
                True
            ),
            "rollback_restored": before_rows == after_rb,
            "no_soft_hold": soft == 0,
        },
    }

    # Normalize jsonb results
    def as_dict(x):
        if isinstance(x, dict):
            return x
        import json

        if isinstance(x, str):
            return json.loads(x)
        # psycopg2 may return dict-like already via Json
        return dict(x) if hasattr(x, "keys") else {"raw": str(x)}

    proof["idempotency_tx_rollback"]["call_1"] = as_dict(r1)
    proof["idempotency_tx_rollback"]["call_2"] = as_dict(r2)
    proof["idempotency_tx_rollback"]["call_3"] = as_dict(r3)
    c1 = proof["idempotency_tx_rollback"]["call_1"]
    c2 = proof["idempotency_tx_rollback"]["call_2"]
    c3 = proof["idempotency_tx_rollback"]["call_3"]
    def concluded_n(d) -> int:
        v = d.get("concluded")
        if v is None:
            return -1
        return int(v)

    proof["assertions"]["second_call_zero_when_first_consumed"] = (
        c1.get("ok") is True
        and c2.get("ok") is True
        and concluded_n(c2) == 0
        and concluded_n(c3) == 0
        and concluded_n(c1) == len(eligible)
    )
    proof["assertions"]["idempotent"] = proof["assertions"][
        "second_call_zero_when_first_consumed"
    ] and proof["assertions"]["rollback_restored"]

    dump("A2_310_APPLY_IDEMPOTENCY_PROOF.json", proof)
    print("PROOF", proof["assertions"])
    print(
        "call1 concluded=",
        c1.get("concluded"),
        "call2=",
        c2.get("concluded"),
        "call3=",
        c3.get("concluded"),
    )
    return 0 if proof["assertions"]["idempotent"] else 2


if __name__ == "__main__":
    raise SystemExit(main())
