#!/usr/bin/env python3
"""A2-310 post-verify: function bodies clean; cron SELECT works; soft-hold absent; orders unrestored."""
from __future__ import annotations

import hashlib
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from _db import connect, confirm_prod, dump, q  # noqa: E402


def main() -> int:
    conn = connect(read_only=False)
    identity = confirm_prod(conn)

    cron = q(
        conn,
        """
        select pg_get_functiondef(p.oid) as def
        from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and p.proname='batata_auto_conclude_delivery_cron'
        limit 1
        """,
    )[0]["def"]
    guest = q(
        conn,
        """
        select pg_get_functiondef(p.oid) as def
        from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and p.proname='batata_guest_confirm_hand_receipt'
        limit 1
        """,
    )[0]["def"]

    # Smoke: fixed predicate SELECT (would have failed before)
    smoke = q(
        conn,
        """
        select count(*)::int as n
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
        """,
    )

    # Broken predicate still errors (documents old bug)
    broken_err = None
    try:
        q(
            conn,
            "select coalesce(o.shipped_at, o.updated_at, o.created_at) from public.orders o limit 1",
        )
    except Exception as e:  # noqa: BLE001
        conn.rollback()
        broken_err = str(e).split("\n")[0][:200]

    # Existing candidate statuses still entregue (not permanently concluded by proof)
    cand = q(
        conn,
        """
        select id::text, status from public.orders
        where id in (
          'c437cfb4-6332-456d-a391-9907a7ce7f45',
          'd02ec800-578d-4f4c-8539-07b9912af48a',
          '361b30cc-f917-436f-870c-8805076e42d4'
        )
        order by created_at
        """,
    )

    # Holder / opacity / 45min / atomic still present
    guard = q(
        conn,
        """
        select pg_get_functiondef(p.oid) as def
        from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and p.proname='batata_orders_guard_product_hold_capacity'
        limit 1
        """,
    )[0]["def"]
    stock = q(
        conn,
        """
        select pg_get_functiondef(p.oid) as def
        from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and p.proname='batata_live_item_stock'
        limit 1
        """,
    )[0]["def"]
    reserve = q(
        conn,
        """
        select pg_get_functiondef(p.oid) as def
        from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and p.proname='batata_reserve_with_policy'
        limit 1
        """,
    )[0]["def"]
    begin = q(
        conn,
        """
        select pg_get_functiondef(p.oid) as def
        from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and p.proname='batata_commerce_checkout_begin'
        limit 1
        """,
    )[0]["def"]
    hand = q(
        conn,
        """
        select pg_get_functiondef(p.oid) as def
        from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and p.proname='batata_seller_mark_hand_enviado'
        limit 1
        """,
    )[0]["def"]

    soft_n = q(
        conn,
        """
        select count(*)::int as n from pg_proc p
        join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and pg_get_functiondef(p.oid) ilike '%pending_soft_hold%'
        """,
    )[0]["n"]

    phase = q(
        conn,
        """
        select pg_get_constraintdef(oid) as def from pg_constraint
        where conrelid='public.orders'::regclass and conname='orders_dpd_phase_chk'
        """,
    )
    status_chk = q(
        conn,
        """
        select pg_get_constraintdef(oid) as def from pg_constraint
        where conrelid='public.orders'::regclass and conname='orders_status_batata_check'
        """,
    )

    # Dart search for intermediates (workspace)
    root = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\lib")
    dart_hits = []
    for p in root.rglob("*.dart"):
        try:
            t = p.read_text(encoding="utf-8")
        except OSError:
            continue
        if "Em trânsito" in t or "case 'entregue'" in t or "orderStatusDisplayPhrase" in t:
            dart_hits.append(str(p))

    out = {
        "identity": identity,
        "cron_sha256": hashlib.sha256(cron.encode()).hexdigest(),
        "guest_sha256": hashlib.sha256(guest.encode()).hexdigest(),
        "cron_clean": {
            "no_updated_at": "updated_at" not in cron,
            "no_bare_delivered_at": not bool(
                re.search(r"(?<![a-z_])delivered_at(?![a-z_])", cron)
            ),
            "uses_shipped_at": "shipped_at" in cron,
            "uses_dpd_delivered_at": "dpd_delivered_at" in cron,
            "uses_created_at": "created_at" in cron,
        },
        "guest_clean": {
            "no_bare_delivered_at": not bool(
                re.search(r"(?<![a-z_])delivered_at(?![a-z_])", guest)
            ),
        },
        "smoke_eligible_count": smoke,
        "legacy_updated_at_still_errors": broken_err,
        "candidates_still_entregue_after_proof_rollback": cand,
        "accumulated": {
            "holder_v_own_hold": "v_own_hold" in guard and "v_own_hold_prod" in guard,
            "opacity_comment_in_stock": "opacity" in stock.lower(),
            "pending_not_in_available": "v_available := v_total - v_blocked - v_reserved_accepted"
            in " ".join(stock.split()),
            "pending_45min": "interval '45 minutes'" in reserve,
            "atomic_revalidate": all(
                x in begin for x in ("stock_race_lost", "pg_advisory_xact_lock", "FOR UPDATE")
            ),
            "hand_mark_rpc": "not_hand_delivery" in hand,
            "no_soft_hold_300": soft_n == 0,
            "dpd_phase_check": phase[0]["def"] if phase else None,
            "status_check_no_dpd_intermediates": not any(
                x in (status_chk[0]["def"] if status_chk else "")
                for x in ("'accept'", "'transit'", "'pickup'", "'labeled'")
            ),
        },
        "dart_phrase_files_in_workspace": dart_hits[:20],
    }
    dump("A2_310_POST_VERIFY.json", out)
    print("post-verify ok", out["cron_clean"], "candidates", cand)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
