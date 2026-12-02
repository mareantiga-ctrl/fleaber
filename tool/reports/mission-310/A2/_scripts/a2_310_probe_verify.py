#!/usr/bin/env python3
"""A2-310: schema check + verify accumulated corrections on PROD (CredMan bpmp…)."""
from __future__ import annotations

import hashlib
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from _db import connect, confirm_prod, dump, q  # noqa: E402

FUNCS = [
    "batata_orders_guard_product_hold_capacity",
    "batata_live_item_stock",
    "batata_lrr_counts_in_cross_block",
    "batata_product_held_qty",
    "batata_reserve_with_policy",
    "batata_commerce_checkout_begin",
    "batata_commerce_checkout_revalidate",
    "batata_commerce_line_availability",
    "batata_seller_mark_hand_enviado",
    "batata_guest_confirm_hand_receipt",
    "batata_auto_conclude_delivery_cron",
    "batata_shipping_method_is_hand",
    "batata_live_item_open_pending_qty",
]

MARKERS = {
    "holder_v_own_hold": ["v_own_hold", "v_own_hold_prod"],
    "opacity_engine_bypass": ["visitor opacity", "engine/service bypass", "batata.allow_live_stock_engine"],
    "pending_45min": ["interval '45 minutes'", "PENDING_APPROVAL"],
    "no_soft_hold_300": ["pending_soft_hold"],
    "atomic_revalidate": ["stock_race_lost", "pg_advisory_xact_lock", "FOR UPDATE"],
    "hand_delivery": ["not_hand_delivery", "batata_shipping_method_is_hand"],
    "fail_closed": ["live_stock_check_failed", "order_live_item_exhausted", "order_hold_exceeds_stock"],
}


def main() -> int:
    conn = connect(read_only=True)
    identity = confirm_prod(conn)
    print("PROD confirmed:", identity)

    cols = q(
        conn,
        """
        select column_name, data_type
        from information_schema.columns
        where table_schema='public' and table_name='orders'
        order by ordinal_position
        """,
    )
    names = {c["column_name"] for c in cols}
    schema = {
        "has_updated_at": "updated_at" in names,
        "has_delivered_at": "delivered_at" in names,
        "has_shipped_at": "shipped_at" in names,
        "has_created_at": "created_at" in names,
        "has_dpd_delivered_at": "dpd_delivered_at" in names,
        "has_dpd_phase": "dpd_phase" in names,
        "has_dpd_accept_at": "dpd_accept_at" in names,
        "column_count": len(names),
        "delivery_related": sorted(
            n
            for n in names
            if "deliver" in n or "ship" in n or n in ("updated_at", "created_at", "status", "dpd_phase")
        ),
    }
    print("schema:", schema)

    check_status = q(
        conn,
        """
        select pg_get_constraintdef(oid) as def
        from pg_constraint
        where conrelid = 'public.orders'::regclass
          and conname = 'orders_status_batata_check'
        """,
    )
    check_phase = q(
        conn,
        """
        select pg_get_constraintdef(oid) as def
        from pg_constraint
        where conrelid = 'public.orders'::regclass
          and conname = 'orders_dpd_phase_chk'
        """,
    )

    bodies = {}
    marker_hits = {}
    for fn in FUNCS:
        rows = q(
            conn,
            """
            select pg_get_functiondef(p.oid) as def
            from pg_proc p
            join pg_namespace n on n.oid = p.pronamespace
            where n.nspname='public' and p.proname=%s
            order by p.oid
            limit 1
            """,
            (fn,),
        )
        if not rows:
            bodies[fn] = {"present": False}
            continue
        src = rows[0]["def"]
        bodies[fn] = {
            "present": True,
            "sha256": hashlib.sha256(src.encode("utf-8")).hexdigest(),
            "bytes": len(src.encode("utf-8")),
            "mentions_updated_at": "updated_at" in src,
            "mentions_delivered_at": "delivered_at" in src and "dpd_delivered_at" not in src.replace(
                "dpd_delivered_at", ""
            ),
            "mentions_dpd_delivered_at": "dpd_delivered_at" in src,
            "mentions_shipped_at": "shipped_at" in src,
        }
        # precise delivered_at (not dpd_delivered_at)
        import re

        bodies[fn]["mentions_bare_delivered_at"] = bool(
            re.search(r"(?<![a-z_])delivered_at(?![a-z_])", src)
        )
        for group, needles in MARKERS.items():
            marker_hits.setdefault(group, {})
            for needle in needles:
                marker_hits[group][f"{fn}::{needle}"] = needle.lower() in src.lower()

    # soft-hold callers
    soft_hold_callers = q(
        conn,
        """
        select p.proname
        from pg_proc p
        join pg_namespace n on n.oid = p.pronamespace
        where n.nspname='public'
          and pg_get_functiondef(p.oid) ilike '%batata_live_item_open_pending_qty%'
          and p.proname <> 'batata_live_item_open_pending_qty'
        order by 1
        """,
    )
    soft_hold_token = q(
        conn,
        """
        select count(*)::int as n
        from pg_proc p
        join pg_namespace n on n.oid = p.pronamespace
        where n.nspname='public'
          and pg_get_functiondef(p.oid) ilike '%pending_soft_hold%'
        """,
    )

    cron_job = q(
        conn,
        """
        select jobid, jobname, schedule, command, active
        from cron.job
        where jobname = 'batata_auto_conclude_delivery'
        """,
    )
    cron_runs = q(
        conn,
        """
        select runid, job_pid, status, return_message,
               start_time::text, end_time::text
        from cron.job_run_details
        where jobid = (select jobid from cron.job where jobname='batata_auto_conclude_delivery')
        order by start_time desc
        limit 12
        """,
    )

    # eligible candidates with FIXED predicate (read-only count; no force)
    eligible_fixed = q(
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

    # broken predicate would fail — document by attempting EXPLAIN of old coalesce in DO block
    broken_select_error = None
    try:
        q(
            conn,
            """
            select o.id
            from public.orders o
            where coalesce(o.shipped_at, o.updated_at, o.created_at)
                  < timezone('utc', now()) - interval '3 days'
            limit 1
            """,
        )
    except Exception as e:  # noqa: BLE001
        conn.rollback()
        broken_select_error = str(e).split("\n")[0][:300]

    status_counts = q(
        conn,
        """
        select lower(coalesce(status,'')) as st, count(*)::int as n
        from public.orders group by 1 order by n desc
        """,
    )
    phase_counts = q(
        conn,
        """
        select coalesce(dpd_phase::text, '<null>') as ph, count(*)::int as n
        from public.orders group by 1 order by n desc
        """,
    )
    flags = q(
        conn,
        """
        select key, enabled, payload::text as payload, note
        from public.fleaber_feature_flags
        where key ilike '%dpd%' or key ilike '%ship_by%'
        order by 1
        """,
    )
    ops_modes = q(
        conn,
        """
        select ops_dpd_mode, ops_stripe_mode, count(*)::int as n
        from public.orders
        group by 1, 2
        order by n desc
        """,
    )
    lives = q(
        conn,
        """
        select status, is_active, count(*)::int as n
        from public.lives
        group by 1, 2
        order by 1, 2
        """,
    )

    # Dart intermediates check (local file)
    dart = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\lib\order_cancel_eligibility.dart")
    dart_txt = dart.read_text(encoding="utf-8") if dart.exists() else ""
    dart_markers = {
        "case_entregue": "case 'entregue'" in dart_txt,
        "phrase_entregue": "'Entregue'" in dart_txt or '"Entregue"' in dart_txt,
        "phase_accept": "case 'accept'" in dart_txt,
        "phase_transit": "case 'transit'" in dart_txt,
        "phase_pickup": "case 'pickup'" in dart_txt,
        "path": str(dart) if dart.exists() else None,
    }

    out = {
        "identity": identity,
        "schema_orders": schema,
        "status_check": check_status,
        "dpd_phase_check": check_phase,
        "functions": bodies,
        "marker_hits": marker_hits,
        "soft_hold": {
            "pending_soft_hold_fn_count": soft_hold_token[0]["n"] if soft_hold_token else None,
            "open_pending_qty_callers": [r["proname"] for r in soft_hold_callers],
        },
        "cron": {"job": cron_job, "recent_runs": cron_runs},
        "eligible_with_fixed_predicate": eligible_fixed,
        "broken_updated_at_select_error": broken_select_error,
        "order_status_counts": status_counts,
        "dpd_phase_counts": phase_counts,
        "feature_flags": flags,
        "ops_modes": ops_modes,
        "lives": lives,
        "dart_dpd_phrases": dart_markers,
        "verdicts_read": {
            "schema_missing_updated_at": schema["has_updated_at"] is False,
            "schema_missing_delivered_at": schema["has_delivered_at"] is False,
            "cron_references_missing_cols": bodies.get("batata_auto_conclude_delivery_cron", {}).get(
                "mentions_updated_at"
            )
            or bodies.get("batata_auto_conclude_delivery_cron", {}).get("mentions_bare_delivered_at"),
            "guest_confirm_mentions_bare_delivered_at": bodies.get(
                "batata_guest_confirm_hand_receipt", {}
            ).get("mentions_bare_delivered_at"),
            "holder_present": any(
                v for k, v in marker_hits.get("holder_v_own_hold", {}).items() if "v_own_hold::" in k or "v_own_hold" in k
            ),
            "no_soft_hold_300_in_motor": (soft_hold_token[0]["n"] if soft_hold_token else -1) == 0
            and len(soft_hold_callers) == 0,
            "dpd_intermediates_in_status_check": False,  # filled below
        },
    }
    st_def = (check_status[0]["def"] if check_status else "") or ""
    out["verdicts_read"]["dpd_intermediates_in_status_check"] = any(
        x in st_def for x in ("accept", "transit", "pickup", "labeled")
    )
    out["verdicts_read"]["dpd_phase_check_present"] = bool(check_phase)
    out["verdicts_read"]["holder_v_own_hold_in_guard"] = bodies.get(
        "batata_orders_guard_product_hold_capacity", {}
    ).get("present") and any(
        marker_hits.get("holder_v_own_hold", {}).get(
            f"batata_orders_guard_product_hold_capacity::{n}"
        )
        for n in ("v_own_hold", "v_own_hold_prod")
    )
    out["verdicts_read"]["pending_45min_in_reserve"] = marker_hits.get("pending_45min", {}).get(
        "batata_reserve_with_policy::interval '45 minutes'", False
    )
    out["verdicts_read"]["atomic_revalidate_markers"] = all(
        marker_hits.get("atomic_revalidate", {}).get(f"batata_commerce_checkout_begin::{n}", False)
        for n in ("stock_race_lost", "pg_advisory_xact_lock", "FOR UPDATE")
    )
    # opacity: look in live_item_stock
    stock_src_rows = q(
        conn,
        """
        select pg_get_functiondef(p.oid) as def
        from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and p.proname='batata_live_item_stock' limit 1
        """,
    )
    stock_src = stock_src_rows[0]["def"] if stock_src_rows else ""
    out["opacity"] = {
        "has_engine_bypass_comment_or_guc": (
            "opacity" in stock_src.lower()
            or "allow_live_stock" in stock_src.lower()
            or "engine" in stock_src.lower() and "bypass" in stock_src.lower()
        ),
        "mentions_live_is_broadcasting": "batata_live_is_broadcasting" in stock_src
        or "live_item_not_found" in stock_src,
        "pending_not_in_available_formula": "pending_bag_qty" in stock_src
        and "v_available := v_total - v_blocked - v_reserved_accepted" in stock_src.replace(" ", " "),
    }
    # normalize spaces for formula check
    compact = " ".join(stock_src.split())
    out["opacity"]["pending_not_subtracted_from_available"] = (
        "v_available := v_total - v_blocked - v_reserved_accepted" in compact
        and "v_available := v_total - v_blocked - v_reserved_accepted -" not in compact
    )

    dump("A2_310_PROBE_VERIFY.json", out)
    # also dump cron + guest defs for provas
    for fn in (
        "batata_auto_conclude_delivery_cron",
        "batata_guest_confirm_hand_receipt",
        "batata_orders_guard_product_hold_capacity",
    ):
        rows = q(
            conn,
            """
            select pg_get_functiondef(p.oid) as def
            from pg_proc p join pg_namespace n on n.oid=p.pronamespace
            where n.nspname='public' and p.proname=%s limit 1
            """,
            (fn,),
        )
        if rows:
            path = Path(__file__).resolve().parents[1] / "provas" / f"fn_{fn}_BEFORE.sql"
            path.write_text(rows[0]["def"], encoding="utf-8")
            work = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\00-fleahub-zips\310-work\A2\provas")
            (work / f"fn_{fn}_BEFORE.sql").write_text(rows[0]["def"], encoding="utf-8")

    print("DONE probe")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
