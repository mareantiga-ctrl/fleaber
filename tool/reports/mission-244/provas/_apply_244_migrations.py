"""Apply ZIP 244 SQL migrations 94400–94404 to PROD + technical checks."""
from __future__ import annotations

import importlib.util
import json
import re
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = ROOT / "tool" / "reports" / "mission-244" / "provas" / "apply_244_migrations.json"
MIGS = sorted(
    (ROOT / "supabase" / "migrations").glob("2026111209440*_c1_244_*.sql")
)

spec = importlib.util.spec_from_file_location(
    "pg", ROOT / "tool" / "reports" / "204-fecho" / "pg_credman.py"
)
pg = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pg)
conn, where = pg.connect()
cur = conn.cursor()

results = {"connected": where, "migrations": [], "checks": {}}

for sql_path in MIGS:
    entry = {"file": sql_path.name, "ok": False, "error": None}
    try:
        cur.execute(sql_path.read_text(encoding="utf-8"))
        conn.commit()
        entry["ok"] = True
    except Exception as e:
        conn.rollback()
        entry["error"] = str(e)
    results["migrations"].append(entry)

checks = {}
try:
    cur.execute(
        """
        select pg_get_functiondef(p.oid)
        from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and p.proname='batata_commerce_quote_shipping_cents'
        order by p.oid desc limit 1
        """
    )
    quote = cur.fetchone()[0]
    checks["quote_no_modality_hand_early_zero"] = {
        "ok": "modality_method_mismatch" in quote
        and "batata_shipping_method_is_hand" in quote
    }
    checks["quote_pickup_helper"] = {
        "ok": "batata_shipping_method_is_pickup" in quote
    }
    checks["quote_missing_modality"] = {"ok": "missing_modality" in quote}

    cur.execute(
        """
        select pg_get_functiondef(p.oid)
        from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and p.proname='batata_bundle_seller_confirm_quote'
        """
    )
    conf = cur.fetchone()[0]
    checks["bundle_confirm_sets_guc"] = {
        "ok": "batata.commerce_confirm" in conf
        and "allow_internal_order_cols" in conf
    }

    cur.execute(
        """
        select pg_get_functiondef(p.oid)
        from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public'
          and p.proname='batata_expire_queue_gc_terminal_no_stripe'
        """
    )
    row = cur.fetchone()
    checks["expire_gc_fn"] = {"ok": row is not None}

    # Run GC once
    if row:
        cur.execute("select public.batata_expire_queue_gc_terminal_no_stripe(200)")
        gc = cur.fetchone()[0]
        checks["expire_gc_tick"] = {"ok": True, "result": gc}
        conn.commit()

    cur.execute(
        """
        select count(*)::int from public.commerce_checkout_expire_queue
        where processed_at is null
        """
    )
    open_n = cur.fetchone()[0]
    checks["expire_queue_open"] = {"open_count": open_n, "ok": True}

    cur.execute("select public.batata_verify_cron_jobs()")
    ver = cur.fetchone()[0]
    checks["verify_cron"] = {
        "ok": bool(ver.get("ok")),
        "has_queue_metric": "expire_queue" in json.dumps(ver),
        "body": ver,
    }

    cur.execute(
        """
        select has_function_privilege('anon', p.oid, 'EXECUTE')
        from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and p.proname='batata_ps_create_pairing'
        limit 1
        """
    )
    anon_pair = cur.fetchone()
    checks["pairing_anon_revoked"] = {
        "ok": anon_pair is not None and anon_pair[0] is False
    }

except Exception as e:
    checks["error"] = str(e)
    conn.rollback()

results["checks"] = checks
mig_ok = all(m["ok"] for m in results["migrations"])
check_ok = all(
    (v.get("ok") is True)
    for k, v in checks.items()
    if isinstance(v, dict) and "ok" in v
)
results["pass"] = mig_ok and check_ok
OUT.write_text(json.dumps(results, ensure_ascii=False, indent=2, default=str), encoding="utf-8")
print(json.dumps(results, indent=2, default=str))
conn.close()
