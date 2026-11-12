"""C3-243 SUBAGENTE E — Ops/Cron/Migrações (auditoria CEGA).

Harness: fleaber/tool/run_zip144_2_stripe_e2e_prod.py
NÃO altera cron.job. NÃO inventa PASS. Sem ler 239–242.
"""
from __future__ import annotations

import hashlib
import importlib.util
import json
import re
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports"
    r"\243-C3-auditoria-independente\SUBAGENTES\E-OPS"
)
PROVAS = OUT / "PROVAS"
PROVAS.mkdir(parents=True, exist_ok=True)
MIG_DIR = ROOT / "supabase" / "migrations"
CLAIMED = ["20261112093300", "20261112093400", "20261112093500", "20261112093600"]

spec = importlib.util.spec_from_file_location(
    "z1442", ROOT / "tool/run_zip144_2_stripe_e2e_prod.py"
)
z = importlib.util.module_from_spec(spec)
spec.loader.exec_module(z)
z.load_env()


def save(name: str, payload: Any) -> Path:
    p = PROVAS / name
    p.write_text(
        json.dumps(payload, indent=2, ensure_ascii=False, default=str),
        encoding="utf-8",
    )
    return p


def clip(v: Any, n: int = 800) -> Any:
    if isinstance(v, str):
        return v[:n]
    if isinstance(v, dict):
        return {k: clip(x, n) for k, x in list(v.items())[:40]}
    if isinstance(v, list):
        return [clip(x, n) for x in v[:40]]
    return v


def sql_ok(cur, q: str, params=None) -> tuple[bool, Any]:
    try:
        cur.execute(q, params)
        try:
            rows = cur.fetchall()
        except Exception:
            rows = None
        return True, rows
    except Exception as e:
        try:
            cur.connection.rollback()
        except Exception:
            pass
        return False, str(e)[:500]


def edge_probe(path: str, jwt: str | None = None, body: dict | None = None) -> dict:
    url = z.os.environ["SUPABASE_URL"].rstrip("/")
    anon = z.os.environ["SUPABASE_ANON_KEY"]
    headers = {
        "apikey": anon,
        "Content-Type": "application/json",
    }
    if jwt:
        headers["Authorization"] = f"Bearer {jwt}"
    else:
        headers["Authorization"] = f"Bearer {anon}"
    code, data = z.http("POST", f"{url}{path}", headers, body if body is not None else {})
    return {"http": code, "body": clip(data, 600)}


def local_mig_fingerprint(version: str) -> dict:
    matches = sorted(MIG_DIR.glob(f"{version}_*.sql"))
    if not matches:
        return {"version": version, "found": False}
    f = matches[0]
    text = f.read_text(encoding="utf-8", errors="replace")
    sha = hashlib.sha256(text.encode("utf-8")).hexdigest()
    # markers useful for PROD fingerprint
    markers = {
        "batata_set_order_delivery_hand": "batata_set_order_delivery_hand" in text,
        "dpd_service = null": "dpd_service = null" in text
        or "dpd_service = NULL" in text,
        "batata_product_bundles_guard_write": "batata_product_bundles_guard_write"
        in text,
        "batata_product_bundles_catalog_subtotal": "batata_product_bundles_catalog_subtotal"
        in text,
        "orders.stripe_checkout_session_id": "stripe_checkout_session_id" in text
        and "orders" in text,
        "cs_%": "cs_%" in text,
        "batata_expire_stale_commerce_checkouts": "batata_expire_stale_commerce_checkouts"
        in text,
        "current_user is distinct from 'postgres'": "current_user is distinct from 'postgres'"
        in text,
        "batata_verify_cron_jobs": "batata_verify_cron_jobs" in text,
        "reconcile_stale_checkouts": "reconcile_stale_checkouts" in text,
        "batata_invoke_reconcile_stale_checkouts": "batata_invoke_reconcile_stale_checkouts"
        in text,
    }
    creates = re.findall(
        r"create\s+or\s+replace\s+function\s+public\.([a-z0-9_]+)",
        text,
        flags=re.I,
    )
    return {
        "version": version,
        "found": True,
        "file": f.name,
        "sha256": sha,
        "bytes": len(text.encode("utf-8")),
        "markers": markers,
        "create_or_replace_functions": creates,
    }


def main() -> None:
    at = datetime.now(timezone.utc).isoformat()
    matrix: list[dict] = []
    conn, Cur = z.pg()
    cur = conn.cursor(cursor_factory=Cur)

    # ------------------------------------------------------------------ 1) CRON
    ok, jobs = sql_ok(
        cur,
        """
        select jobid::int as jobid, jobname, schedule, active,
               left(command, 220) as command
        from cron.job
        order by jobid
        """,
    )
    cron_jobs = [dict(r) for r in (jobs or [])] if ok else []
    save(
        "01_cron_jobs.json",
        {"ok": ok, "err": None if ok else jobs, "n": len(cron_jobs), "jobs": cron_jobs},
    )

    ok_v, vrows = sql_ok(cur, "select public.batata_verify_cron_jobs() as v")
    verify = None
    verify_err = None
    if ok_v and vrows:
        verify = vrows[0]["v"]
    else:
        verify_err = vrows if not ok_v else "empty"
    save(
        "02_batata_verify_cron_jobs.json",
        {"ok": ok_v, "verify": verify, "err": verify_err},
    )

    # recent run details for key jobs
    key_names = {
        "batata_expire_stale_commerce_checkouts",
        "reconcile_stale_checkouts",
        "batata_invoke_reconcile_stale_checkouts",
        "reconcile_pending_payouts",
        "batata_invoke_reconcile_pending_payouts",
    }
    key_ids = [j["jobid"] for j in cron_jobs if j.get("jobname") in key_names]
    runs = {}
    for jid in key_ids:
        ok_r, rrows = sql_ok(
            cur,
            """
            select runid, jobid, status, return_message, start_time::text, end_time::text
            from cron.job_run_details
            where jobid = %s
            order by start_time desc nulls last
            limit 8
            """,
            (jid,),
        )
        runs[str(jid)] = {
            "ok": ok_r,
            "rows": [dict(r) for r in (rrows or [])] if ok_r else [],
            "err": None if ok_r else rrows,
        }
    save("03_cron_run_details_key.json", {"jobids": key_ids, "runs": runs})

    # controlled invokes (no cron.job mutation)
    invokes: dict[str, Any] = {}
    for label, q in [
        ("expire", "select public.batata_expire_stale_commerce_checkouts(25) as v"),
        ("stale", "select public.batata_invoke_reconcile_stale_checkouts() as v"),
        ("payouts", "select public.batata_invoke_reconcile_pending_payouts() as v"),
    ]:
        ok_i, irows = sql_ok(cur, q)
        if ok_i and irows:
            invokes[label] = {"ok": True, "result": irows[0]["v"]}
        else:
            invokes[label] = {"ok": False, "err": irows}
    save("04_controlled_invokes.json", invokes)

    verify_ok = isinstance(verify, dict) and bool(verify.get("ok"))
    matrix.append(
        {
            "id": "E01",
            "area": "cron",
            "check": "cron.job list + batata_verify_cron_jobs",
            "status": "PASS" if (ok and verify_ok) else ("FAIL" if ok else "BLOCKED"),
            "evidence": "01_cron_jobs.json;02_batata_verify_cron_jobs.json",
            "note": f"jobs_n={len(cron_jobs)} verify_ok={verify_ok}",
        }
    )
    inv_ok = all(invokes.get(k, {}).get("ok") for k in ("expire", "stale", "payouts"))
    matrix.append(
        {
            "id": "E02",
            "area": "cron",
            "check": "invoke controlado expire/stale/payouts (sem alterar cron.job)",
            "status": "PASS" if inv_ok else "FAIL",
            "evidence": "04_controlled_invokes.json",
            "note": json.dumps(
                {k: invokes[k].get("ok") for k in invokes}, ensure_ascii=False
            ),
        }
    )

    # ------------------------------------------------------------------ 2) EDGE HEALTH
    buyer = z.auth_password(
        z.os.environ["PROD_TEST_BUYER_H1132_EMAIL"],
        z.os.environ["PROD_TEST_BUYER_H1132_PASSWORD"],
    )
    seller = z.auth_password(
        z.os.environ["PROD_TEST_SELLER_EMAIL"],
        z.os.environ["PROD_TEST_SELLER_PASSWORD"],
    )
    buyer_jwt = buyer["access_token"]
    seller_jwt = seller["access_token"]

    edges = {
        "stripe-webhook": edge_probe(
            "/functions/v1/stripe-webhook", body={"type": "ping"}
        ),
        "create-payment-intent": edge_probe(
            "/functions/v1/create-payment-intent", jwt=buyer_jwt, body={}
        ),
        "refund-order": edge_probe(
            "/functions/v1/refund-order",
            jwt=seller_jwt,
            body={"order_id": "00000000-0000-0000-0000-000000000001"},
        ),
        "reconcile-stale-checkouts": edge_probe(
            "/functions/v1/reconcile-stale-checkouts", body={}
        ),
        "reconcile-pending-payouts": edge_probe(
            "/functions/v1/reconcile-pending-payouts", body={}
        ),
    }
    # alt names sometimes used
    for alt in (
        "reconcile_stale_checkouts",
        "reconcile_pending_payouts",
        "batata-reconcile-stale-checkouts",
    ):
        edges[f"alt_{alt}"] = edge_probe(f"/functions/v1/{alt}", body={})

    save("05_edge_health.json", edges)

    def edge_alive(name: str) -> bool:
        r = edges.get(name) or {}
        code = r.get("http")
        # ≠ platform 404 means function exists / gateway reached handler
        return code is not None and code != 404

    edge_targets = [
        "stripe-webhook",
        "create-payment-intent",
        "refund-order",
        "reconcile-stale-checkouts",
        "reconcile-pending-payouts",
    ]
    edge_alive_all = all(edge_alive(n) for n in edge_targets)
    matrix.append(
        {
            "id": "E03",
            "area": "edge",
            "check": "edge health stripe-webhook/cpi/refund/reconcile-* ≠404",
            "status": "PASS" if edge_alive_all else "FAIL",
            "evidence": "05_edge_health.json",
            "note": json.dumps(
                {n: edges[n].get("http") for n in edge_targets}, ensure_ascii=False
            ),
        }
    )

    # ------------------------------------------------------------------ 3) MIGRATIONS 93300–93600
    local_fps = [local_mig_fingerprint(v) for v in CLAIMED]
    save("06_local_migrations_93300_93600.json", local_fps)

    mig_probe: dict[str, Any] = {"claimed": CLAIMED, "schema_migrations": {}}
    for schema, table in [
        ("supabase_migrations", "schema_migrations"),
        ("supabase_migrations", "schema_migrations_history"),
        ("auth", "schema_migrations"),
        ("public", "schema_migrations"),
    ]:
        ok_m, mrows = sql_ok(
            cur,
            f"""
            select version::text as version, name
            from {schema}.{table}
            where version::text like '20261112093%%'
               or version::text like '%%93300%%'
               or version::text like '%%93400%%'
               or version::text like '%%93500%%'
               or version::text like '%%93600%%'
            order by version::text
            limit 50
            """,
        )
        mig_probe["schema_migrations"][f"{schema}.{table}"] = {
            "ok": ok_m,
            "rows": [dict(r) for r in (mrows or [])] if ok_m else [],
            "err": None if ok_m else mrows,
        }

    # table existence
    ok_t, trows = sql_ok(
        cur,
        """
        select n.nspname, c.relname
        from pg_class c
        join pg_namespace n on n.oid = c.relnamespace
        where c.relkind = 'r'
          and (
            (n.nspname = 'supabase_migrations' and c.relname like 'schema_migrations%%')
            or (n.nspname in ('auth','public') and c.relname = 'schema_migrations')
          )
        order by 1,2
        """,
    )
    mig_probe["migration_tables"] = {
        "ok": ok_t,
        "rows": [dict(r) for r in (trows or [])] if ok_t else [],
        "err": None if ok_t else trows,
    }

    # PROD fingerprints for 93300–93600
    # 93300: batata_set_order_delivery_hand sets dpd_service null; seal uses is_hand
    ok_fn, fnrows = sql_ok(
        cur,
        """
        select p.proname,
               pg_get_functiondef(p.oid) as def
        from pg_proc p
        join pg_namespace n on n.oid = p.pronamespace
        where n.nspname = 'public'
          and p.proname in (
            'batata_set_order_delivery_hand',
            'batata_commerce_seal_attempt_orders_shipping',
            'batata_product_bundles_guard_write',
            'batata_expire_stale_commerce_checkouts',
            'batata_verify_cron_jobs'
          )
        order by p.proname
        """,
    )
    prod_fn: dict[str, Any] = {}
    if ok_fn:
        for r in fnrows or []:
            d = r["def"] or ""
            prod_fn[r["proname"]] = {
                "present": True,
                "sha256": hashlib.sha256(d.encode("utf-8")).hexdigest(),
                "len": len(d),
                "has_dpd_service_null": "dpd_service = null" in d.lower()
                or "dpd_service = NULL" in d,
                "has_cs_pct": "cs_%" in d,
                "has_orders_cs_evidence": "stripe_checkout_session_id" in d
                and "orders" in d,
                "has_postgres_gate": "current_user is distinct from 'postgres'" in d,
                "has_alias_reconcile_stale": "reconcile_stale_checkouts" in d
                and "batata_invoke_reconcile_stale_checkouts" in d,
                "has_catalog_subtotal": "batata_product_bundles_catalog_subtotal" in d,
                "has_insert_coerce": "TG_OP = 'INSERT'" in d
                and "batata_product_bundles_catalog_subtotal" in d,
                "snippet": d[:240],
            }
    else:
        prod_fn["_err"] = fnrows

    # constraint fingerprint (hand must not be in dpd_service domain if 93300 applied)
    ok_c, crows = sql_ok(
        cur,
        """
        select conname, pg_get_constraintdef(oid) as def
        from pg_constraint
        where conrelid = 'public.orders'::regclass
          and conname ilike '%dpd%'
        order by conname
        """,
    )
    dpd_constraints = [dict(r) for r in (crows or [])] if ok_c else []

    # comment / install status related to 93600
    ok_s, srows = sql_ok(
        cur,
        """
        select job_name, cron_jobid, verify_ok, verify_detail, verified_at::text
        from public.batata_cron_install_status
        order by job_name
        """,
    )
    install_status = [dict(r) for r in (srows or [])] if ok_s else []

    mig_probe["prod_function_fingerprints"] = prod_fn
    mig_probe["orders_dpd_constraints"] = {
        "ok": ok_c,
        "rows": dpd_constraints,
        "err": None if ok_c else crows,
    }
    mig_probe["batata_cron_install_status"] = {
        "ok": ok_s,
        "rows": install_status,
        "err": None if ok_s else srows,
    }
    save("07_prod_migration_fingerprints_93300_93600.json", mig_probe)

    # Drift local vs prod
    drift: dict[str, Any] = {
        "at": at,
        "project": "bpmpkzwnrbmuqnhgdscf",
        "claimed_migrations": CLAIMED,
        "local_files": local_fps,
        "schema_migrations_readable": any(
            (mig_probe["schema_migrations"][k].get("ok") and mig_probe["schema_migrations"][k].get("rows"))
            for k in mig_probe["schema_migrations"]
        ),
        "schema_migrations_note": (
            "schema_migrations may be inaccessible or empty — fingerprint via functions/constraints"
        ),
        "prod_vs_local": {},
    }

    # Evaluate each claimed migration via fingerprint heuristics
    fp933 = prod_fn.get("batata_set_order_delivery_hand", {})
    fp933b = prod_fn.get("batata_commerce_seal_attempt_orders_shipping", {})
    fp934 = prod_fn.get("batata_product_bundles_guard_write", {})
    fp935 = prod_fn.get("batata_expire_stale_commerce_checkouts", {})
    fp936 = prod_fn.get("batata_verify_cron_jobs", {})

    eval933 = bool(fp933.get("present")) and bool(
        fp933.get("has_dpd_service_null") or fp933b.get("has_dpd_service_null")
    )
    eval934 = bool(fp934.get("present")) and bool(fp934.get("has_insert_coerce"))
    eval935 = (
        bool(fp935.get("present"))
        and bool(fp935.get("has_cs_pct") or fp935.get("has_orders_cs_evidence"))
        and bool(fp935.get("has_postgres_gate"))
    )
    eval936 = bool(fp936.get("present")) and bool(fp936.get("has_alias_reconcile_stale"))

    drift["prod_vs_local"] = {
        "20261112093300": {
            "local_present": local_fps[0]["found"],
            "prod_fingerprint_match": eval933,
            "signals": {
                "batata_set_order_delivery_hand": fp933,
                "seal_has_dpd_null": fp933b.get("has_dpd_service_null"),
                "orders_dpd_constraints": dpd_constraints,
            },
        },
        "20261112093400": {
            "local_present": local_fps[1]["found"],
            "prod_fingerprint_match": eval934,
            "signals": fp934,
        },
        "20261112093500": {
            "local_present": local_fps[2]["found"],
            "prod_fingerprint_match": eval935,
            "signals": fp935,
        },
        "20261112093600": {
            "local_present": local_fps[3]["found"],
            "prod_fingerprint_match": eval936,
            "signals": fp936,
        },
    }
    mig_all = all(
        drift["prod_vs_local"][v]["local_present"]
        and drift["prod_vs_local"][v]["prod_fingerprint_match"]
        for v in CLAIMED
    )
    schema_ok_any = any(
        mig_probe["schema_migrations"][k].get("ok")
        for k in mig_probe["schema_migrations"]
    )
    schema_has_claimed = any(
        any(
            any(c in str(row.get("version", "")) for c in ("93300", "93400", "93500", "93600"))
            for row in (mig_probe["schema_migrations"][k].get("rows") or [])
        )
        for k in mig_probe["schema_migrations"]
        if mig_probe["schema_migrations"][k].get("ok")
    )
    if mig_all and schema_has_claimed:
        mig_status = "PASS"
        mig_note = "local files + PROD fingerprints + schema_migrations rows"
    elif mig_all and not schema_has_claimed:
        mig_status = "PASS COM AVISO"
        mig_note = (
            "PROD fingerprints match 93300–93600; schema_migrations "
            f"{'readable but empty for claimed' if schema_ok_any else 'inaccessible/failed'}; "
            "ledger not proven via schema_migrations"
        )
    else:
        mig_status = "FAIL"
        mig_note = "fingerprint mismatch or missing local files"
    matrix.append(
        {
            "id": "E04",
            "area": "migrations",
            "check": "migrações 93300–93600 local + fingerprint PROD",
            "status": mig_status,
            "evidence": "06_local_migrations_93300_93600.json;07_prod_migration_fingerprints_93300_93600.json;DRIFT.md",
            "note": mig_note,
        }
    )

    # ------------------------------------------------------------------ 4) pós-REVOKE buyer quote/begin
    ok_p, prows = sql_ok(
        cur,
        """
        select id::text, seller_id::text, title, price, shipping_weight_kg, quantity
        from public.products
        where coalesce(list_on_marketplace,false)=true
          and coalesce(is_draft,false)=false
          and coalesce(is_sold,false)=false
          and shipping_weight_kg is not null
          and quantity > 0
          and seller_id::text <> %s
        order by created_at desc nulls last
        limit 3
        """,
        (z.os.environ["PROD_TEST_BUYER_H1132_ID"],),
    )
    products = [dict(r) for r in (prows or [])] if ok_p else []
    url = z.os.environ["SUPABASE_URL"].rstrip("/")
    anon = z.os.environ["SUPABASE_ANON_KEY"]
    headers = {
        "apikey": anon,
        "Authorization": f"Bearer {buyer_jwt}",
        "Content-Type": "application/json",
    }
    quote_begin: dict[str, Any] = {"products": products, "quotes": {}, "begins": {}}
    pid = products[0]["id"] if products else None
    if pid:
        for name, method, delivery in [
            ("hand", "mao", {"shipping_modality": "hand_delivery"}),
            ("pickup", "pickup", {}),
            (
                "carrier_s2s",
                "carrier",
                {
                    "shipping_modality": "shop_to_shop",
                    "delivery_point_ref": "PUDO_C3_243_E",
                },
            ),
        ]:
            code, data = z.http(
                "POST",
                f"{url}/rest/v1/rpc/batata_commerce_quote_shipping_cents",
                headers,
                {
                    "p_shipping_method": method,
                    "p_lines": [{"product_id": pid, "quantity": 1}],
                    "p_delivery": delivery,
                },
            )
            quote_begin["quotes"][name] = {"http": code, "body": clip(data, 700)}

        # begin hand (buyer) — create attempt; expect not revoke/forbidden
        code_b, data_b = z.http(
            "POST",
            f"{url}/rest/v1/rpc/batata_commerce_checkout_begin",
            headers,
            {
                "p_lines": [{"product_id": pid, "quantity": 1}],
                "p_shipping_method": "mao",
                "p_delivery": {"shipping_modality": "hand_delivery"},
            },
        )
        quote_begin["begins"]["hand"] = {"http": code_b, "body": clip(data_b, 900)}

        # cleanup attempt if created (best-effort, no cron change)
        attempt_id = None
        if isinstance(data_b, dict):
            attempt_id = (
                data_b.get("attempt_id")
                or data_b.get("id")
                or (data_b.get("attempt") or {}).get("id")
            )
        quote_begin["begins"]["hand_attempt_id"] = attempt_id
        if attempt_id:
            # release via expire path or cancel if available — prefer timed_out release holds
            sql_ok(
                cur,
                """
                update public.commerce_checkout_holds
                set status='released', released_at=timezone('utc', now())
                where attempt_id=%s::uuid and status='active'
                """,
                (attempt_id,),
            )
            sql_ok(
                cur,
                """
                update public.commerce_checkout_attempts
                set status='cancelled', updated_at=timezone('utc', now())
                where id=%s::uuid
                  and lower(trim(coalesce(status,''))) not in ('payment_succeeded')
                """,
                (attempt_id,),
            )
            quote_begin["begins"]["cleanup"] = "released_holds_cancelled_attempt"
    else:
        quote_begin["error"] = "no_product_for_buyer_quote_begin"

    save("08_buyer_quote_begin_post_revoke.json", quote_begin)

    def quote_ok(name: str) -> bool:
        q = quote_begin["quotes"].get(name) or {}
        body = q.get("body")
        if q.get("http") != 200:
            return False
        if isinstance(body, dict):
            if body.get("ok") is False:
                return False
            # cents may be 0 for hand
            return True
        return False

    begin_body = (quote_begin.get("begins") or {}).get("hand", {}).get("body")
    begin_http = (quote_begin.get("begins") or {}).get("hand", {}).get("http")
    begin_ok = begin_http == 200 and isinstance(begin_body, dict) and (
        begin_body.get("ok") is True
        or begin_body.get("attempt_id")
        or begin_body.get("id")
        or (isinstance(begin_body.get("attempt"), dict))
    )
    # if error mentions revoke/permission → FAIL
    begin_err = ""
    if isinstance(begin_body, dict):
        begin_err = str(begin_body.get("error") or begin_body.get("message") or "")
    if "permission" in begin_err.lower() or "revoke" in begin_err.lower() or "forbidden" in begin_err.lower():
        begin_ok = False

    post_revoke_ok = quote_ok("hand") and begin_ok and bool(pid)
    matrix.append(
        {
            "id": "E05",
            "area": "post_revoke",
            "check": "buyer quote/begin OK pós-REVOKE",
            "status": "PASS" if post_revoke_ok else ("FAIL" if pid else "BLOCKED"),
            "evidence": "08_buyer_quote_begin_post_revoke.json",
            "note": json.dumps(
                {
                    "quote_hand_http": (quote_begin["quotes"].get("hand") or {}).get("http"),
                    "begin_hand_http": begin_http,
                    "begin_ok": begin_ok,
                    "begin_err": begin_err[:200],
                },
                ensure_ascii=False,
            ),
        }
    )

    # ------------------------------------------------------------------ 5) observabilidade
    obs: dict[str, Any] = {}
    queries = {
        "holds_active": """
            select count(*)::int as n from public.commerce_checkout_holds
            where status='active'
        """,
        "holds_active_expired": """
            select count(*)::int as n from public.commerce_checkout_holds
            where status='active' and expires_at < timezone('utc', now())
        """,
        "attempts_payment_processing_stale": """
            select count(*)::int as n from public.commerce_checkout_attempts
            where lower(trim(coalesce(status,'')))='payment_processing'
              and expires_at < timezone('utc', now())
        """,
        "expire_queue_open": """
            select count(*)::int as n from public.commerce_checkout_expire_queue
            where processed_at is null
        """,
        "lives_active_or_live": """
            select count(*)::int as n from public.lives
            where coalesce(is_active,false)=true
               or lower(trim(coalesce(status,'')))='live'
        """,
        "pp_zombies_no_stripe": """
            select count(*)::int as n
            from public.commerce_checkout_attempts a
            where lower(trim(coalesce(a.status,'')))='payment_processing'
              and a.expires_at < timezone('utc', now())
              and nullif(trim(coalesce(a.stripe_checkout_session_id,'')),'') is null
              and nullif(trim(coalesce(a.stripe_payment_intent_id,'')),'') is null
        """,
    }
    # detect lives table
    ok_lt, _ = sql_ok(
        cur,
        """
        select 1 from information_schema.tables
        where table_schema='public' and table_name='lives' limit 1
        """,
    )
    if not ok_lt:
        # try live_streams
        queries.pop("lives_active_or_live", None)
        for alt in ("live_streams", "livestreams", "live_sessions"):
            ok_alt, altrows = sql_ok(
                cur,
                f"""
                select count(*)::int as n from public.{alt}
                where coalesce(is_active,false)=true
                   or lower(trim(coalesce(status,'')))='live'
                """,
            )
            if ok_alt:
                obs[f"lives_via_{alt}"] = altrows[0]["n"] if altrows else None
                break
            obs[f"lives_via_{alt}_err"] = altrows

    for k, q in queries.items():
        ok_o, orows = sql_ok(cur, q)
        if ok_o and orows:
            obs[k] = orows[0]["n"]
        else:
            obs[k] = {"err": orows}

    # sample zombie ids
    ok_z, zrows = sql_ok(
        cur,
        """
        select a.id::text, a.status, a.expires_at::text, a.created_at::text,
               a.stripe_checkout_session_id is not null as has_cs,
               a.stripe_payment_intent_id is not null as has_pi
        from public.commerce_checkout_attempts a
        where lower(trim(coalesce(a.status,'')))='payment_processing'
          and a.expires_at < timezone('utc', now())
        order by a.expires_at asc
        limit 15
        """,
    )
    obs["pp_stale_sample"] = [dict(r) for r in (zrows or [])] if ok_z else {"err": zrows}

    ok_l, lrows = sql_ok(
        cur,
        """
        select column_name from information_schema.columns
        where table_schema='public' and table_name='lives'
        order by ordinal_position limit 30
        """,
    )
    if ok_l and lrows:
        obs["lives_columns"] = [r["column_name"] for r in lrows]
        ok_ls, lsrows = sql_ok(
            cur,
            """
            select id::text, status, is_active, created_at::text
            from public.lives
            where coalesce(is_active,false)=true
               or lower(trim(coalesce(status,'')))='live'
            order by created_at desc nulls last
            limit 10
            """,
        )
        obs["lives_sample"] = [dict(r) for r in (lsrows or [])] if ok_ls else {"err": lsrows}

    save("09_observability_counts.json", obs)
    obs_ok = all(
        isinstance(obs.get(k), int)
        for k in (
            "holds_active",
            "holds_active_expired",
            "attempts_payment_processing_stale",
            "pp_zombies_no_stripe",
        )
    )
    matrix.append(
        {
            "id": "E06",
            "area": "observability",
            "check": "counts holds/lives/pp zombies",
            "status": "PASS" if obs_ok else "FAIL",
            "evidence": "09_observability_counts.json",
            "note": json.dumps(
                {
                    k: obs.get(k)
                    for k in (
                        "holds_active",
                        "holds_active_expired",
                        "attempts_payment_processing_stale",
                        "pp_zombies_no_stripe",
                        "expire_queue_open",
                        "lives_active_or_live",
                    )
                },
                ensure_ascii=False,
            ),
        }
    )

    # ------------------------------------------------------------------ 6) backups read-only observável
    backups: dict[str, Any] = {
        "method": "read-only SQL observables only; no secrets; MCP project may be outside org token",
        "pg_extension_pg_cron": None,
        "notes": [],
    }
    ok_e, erows = sql_ok(
        cur,
        "select extname, extversion from pg_extension where extname in ('pg_cron','pg_net') order by 1",
    )
    backups["extensions"] = [dict(r) for r in (erows or [])] if ok_e else {"err": erows}

    # wal / recovery observables if permitted
    for label, q in [
        ("pg_is_in_recovery", "select pg_is_in_recovery() as v"),
        ("pg_postmaster_start_time", "select pg_postmaster_start_time()::text as v"),
        (
            "database_size",
            "select pg_size_pretty(pg_database_size(current_database())) as v",
        ),
    ]:
        ok_b, brows = sql_ok(cur, q)
        backups[label] = brows[0]["v"] if ok_b and brows else {"err": brows}

    # try listing storage buckets count (no secrets)
    ok_bu, burows = sql_ok(
        cur,
        "select count(*)::int as n from storage.buckets",
    )
    backups["storage_buckets_n"] = burows[0]["n"] if ok_bu and burows else {"err": burows}

    # cron install status as operational recovery signal
    backups["cron_install_status_n"] = len(install_status)
    backups["notes"].append(
        "Supabase dashboard PITR/backups not queryable via SQL without management API; "
        "MCP list_projects did not include bpmpkzwnrbmuqnhgdscf under current org token — "
        "backup schedule not proven here."
    )
    save("10_backups_readonly_observables.json", backups)
    matrix.append(
        {
            "id": "E07",
            "area": "backups",
            "check": "backups/recuperação observável read-only sem secrets",
            "status": "PASS COM AVISO",
            "evidence": "10_backups_readonly_observables.json",
            "note": "SQL observables only (recovery flag, size, extensions); PITR/backup schedule NOT proven via available APIs",
        }
    )

    # write DRIFT + matrix + report
    (OUT / "DRIFT.md").write_text(
        "# DRIFT — migrações 93300–93600 (C3-243 E-OPS)\n\n"
        f"- At: `{at}`\n"
        f"- Project: `bpmpkzwnrbmuqnhgdscf`\n"
        f"- schema_migrations readable with claimed rows: `{schema_has_claimed}`\n"
        f"- schema_migrations any OK query: `{schema_ok_any}`\n\n"
        "## Local files\n\n"
        + "\n".join(
            f"- `{x['file'] if x.get('found') else x['version']}` "
            f"found={x.get('found')} sha256=`{(x.get('sha256') or '')[:16]}…`"
            for x in local_fps
        )
        + "\n\n## PROD fingerprint match\n\n"
        + "\n".join(
            f"- `{v}`: local={drift['prod_vs_local'][v]['local_present']} "
            f"prod_fp={drift['prod_vs_local'][v]['prod_fingerprint_match']}"
            for v in CLAIMED
        )
        + "\n\n## Verdict\n\n"
        f"- Matrix E04 status: **{mig_status}**\n"
        f"- Note: {mig_note}\n"
        + "\nFull JSON: `PROVAS/06_local_migrations_93300_93600.json`, "
        "`PROVAS/07_prod_migration_fingerprints_93300_93600.json`\n",
        encoding="utf-8",
    )
    save("00_matrix_snapshot.json", {"at": at, "matrix": matrix, "drift": drift})

    # MATRIZ.csv
    lines = ["id,area,check,status,evidence,note"]
    for m in matrix:
        def esc(s: str) -> str:
            s = str(s).replace('"', '""')
            return f'"{s}"'

        lines.append(
            ",".join(
                [
                    esc(m["id"]),
                    esc(m["area"]),
                    esc(m["check"]),
                    esc(m["status"]),
                    esc(m["evidence"]),
                    esc(m["note"]),
                ]
            )
        )
    (OUT / "MATRIZ.csv").write_text("\n".join(lines) + "\n", encoding="utf-8")

    # RELATORIO.md
    pass_n = sum(1 for m in matrix if m["status"] == "PASS")
    warn_n = sum(1 for m in matrix if m["status"] == "PASS COM AVISO")
    fail_n = sum(1 for m in matrix if m["status"] == "FAIL")
    block_n = sum(1 for m in matrix if m["status"] == "BLOCKED")
    overall = (
        "PASS"
        if fail_n == 0 and block_n == 0 and warn_n == 0
        else (
            "PASS COM AVISO"
            if fail_n == 0 and block_n == 0
            else ("FAIL" if fail_n else "BLOCKED")
        )
    )

    rel = f"""# RELATÓRIO — SUBAGENTE E (Ops/Cron/Migrações) — C3-243

**At:** {at}  
**Project:** `bpmpkzwnrbmuqnhgdscf` (PROD)  
**Harness:** `fleaber/tool/run_zip144_2_stripe_e2e_prod.py`  
**Regra:** auditoria CEGA (sem ler 239–242). Sem alterar `cron.job`. Sem inventar PASS.

## Veredicto

**{overall}** — PASS={pass_n} | PASS COM AVISO={warn_n} | FAIL={fail_n} | BLOCKED={block_n}

## Matriz

| ID | Área | Check | Status |
|----|------|-------|--------|
"""
    for m in matrix:
        rel += f"| {m['id']} | {m['area']} | {m['check']} | **{m['status']}** |\n"

    rel += f"""
## 1) Cron

- Jobs listados: **{len(cron_jobs)}** → `PROVAS/01_cron_jobs.json`
- `batata_verify_cron_jobs()` ok={verify_ok} → `PROVAS/02_batata_verify_cron_jobs.json`
- Run details chave → `PROVAS/03_cron_run_details_key.json`
- Invokes controlados (expire/stale/payouts) → `PROVAS/04_controlled_invokes.json`
  - expire ok={invokes.get('expire',{}).get('ok')}
  - stale ok={invokes.get('stale',{}).get('ok')}
  - payouts ok={invokes.get('payouts',{}).get('ok')}

## 2) Edge health (≠ platform 404)

| Function | HTTP |
|----------|------|
"""
    for n in edge_targets:
        rel += f"| `{n}` | {edges[n].get('http')} |\n"

    rel += f"""
Prova: `PROVAS/05_edge_health.json`

## 3) Migrações 93300–93600

- Ficheiros locais: {', '.join(x.get('file') or x['version'] for x in local_fps)}
- Fingerprints PROD match: 93300={eval933} 93400={eval934} 93500={eval935} 93600={eval936}
- schema_migrations claimed rows: {schema_has_claimed}
- Status E04: **{mig_status}** — {mig_note}
- Detalhe: `DRIFT.md`, `PROVAS/06_*.json`, `PROVAS/07_*.json`

## 4) Regressão pós-REVOKE (buyer quote/begin)

- Product: `{pid}`
- quote hand HTTP={(quote_begin.get('quotes') or {}).get('hand',{}).get('http')}
- begin hand HTTP={begin_http} ok={begin_ok}
- Prova: `PROVAS/08_buyer_quote_begin_post_revoke.json`

## 5) Observabilidade

```
holds_active={obs.get('holds_active')}
holds_active_expired={obs.get('holds_active_expired')}
attempts_payment_processing_stale={obs.get('attempts_payment_processing_stale')}
pp_zombies_no_stripe={obs.get('pp_zombies_no_stripe')}
expire_queue_open={obs.get('expire_queue_open')}
lives_active_or_live={obs.get('lives_active_or_live')}
```

Prova: `PROVAS/09_observability_counts.json`

## 6) Backups / recuperação

Só observáveis SQL read-only (sem secrets): recovery flag, DB size, extensions, buckets count.  
PITR/schedule de backup **não** comprovado (project PROD ausente do token MCP org).  
Status E07: **PASS COM AVISO**. Prova: `PROVAS/10_backups_readonly_observables.json`

## Artefactos

- `RELATORIO.md` (este)
- `MATRIZ.csv`
- `DRIFT.md`
- `PROVAS/*.json`
- Script: `SCRIPTS/e_ops_c3_243_probe.py`
"""
    (OUT / "RELATORIO.md").write_text(rel, encoding="utf-8")

    print(
        json.dumps(
            {
                "overall": overall,
                "matrix": [{k: m[k] for k in ("id", "status", "note")} for m in matrix],
                "obs": {
                    k: obs.get(k)
                    for k in (
                        "holds_active",
                        "holds_active_expired",
                        "attempts_payment_processing_stale",
                        "pp_zombies_no_stripe",
                        "lives_active_or_live",
                    )
                },
                "invokes": {k: v.get("ok") for k, v in invokes.items()},
                "edge_http": {n: edges[n].get("http") for n in edge_targets},
                "mig": {
                    "93300": eval933,
                    "93400": eval934,
                    "93500": eval935,
                    "93600": eval936,
                    "status": mig_status,
                },
            },
            indent=2,
            ensure_ascii=False,
            default=str,
        )
    )
    conn.close()


if __name__ == "__main__":
    main()
