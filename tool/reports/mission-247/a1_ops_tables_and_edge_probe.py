"""PROD RO: list ops/stripe tables + probe already-deployed Edge secret functions (no deploy)."""
from __future__ import annotations

import importlib.util
import json
import urllib.error
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = ROOT / "tool" / "reports" / "mission-247" / "provas" / "a1"
OUT.mkdir(parents=True, exist_ok=True)

_spec = importlib.util.spec_from_file_location(
    "pg_credman", ROOT / "tool" / "reports" / "204-fecho" / "pg_credman.py"
)
assert _spec and _spec.loader
_pg = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_pg)


def main() -> int:
    conn, where = _pg.connect()
    cur = conn.cursor()
    report: dict = {
        "at": datetime.now(timezone.utc).isoformat(),
        "db": where,
        "tables": [],
        "edge_probes": {},
        "n04_classification": [],
    }

    cur.execute(
        """
        select table_schema, table_name
        from information_schema.tables
        where table_schema in ('public', 'vault', 'auth')
          and (
            table_name ilike '%ops%'
            or table_name ilike '%stripe%'
            or table_name ilike '%secret%'
            or table_name ilike '%config%'
            or table_name ilike '%flag%'
          )
        order by 1, 2
        """
    )
    report["tables"] = [{"schema": r[0], "name": r[1]} for r in cur.fetchall()]

    # N04 classify without Stripe: payment_method buckets
    cur.execute(
        """
        select coalesce(nullif(trim(payment_method), ''), '(null)') as method,
               count(*) as n,
               count(*) filter (where stripe_payment_intent_id is not null) as with_pi,
               count(*) filter (where checkout_attempt_id is not null) as with_attempt
        from public.orders
        where lower(trim(status)) = 'pago'
          and amount_paid_cents is null
        group by 1
        order by n desc
        """
    )
    cols = [d[0] for d in cur.description]
    report["n04_classification"] = [dict(zip(cols, r)) for r in cur.fetchall()]

    # Duplicate notif evidence (F245-09)
    cur.execute(
        """
        select kind, left(title, 40) as title, count(*) as n,
               count(distinct dedupe_key) as distinct_dedupe,
               count(*) filter (where dedupe_key is null) as null_dedupe
        from public.user_notifications
        where created_at > now() - interval '14 days'
          and (
            title ilike '%aguardar pagamento%'
            or kind ilike '%reservation_pending%'
          )
        group by 1, 2
        order by n desc
        limit 20
        """
    )
    cols = [d[0] for d in cur.description]
    report["notif_pending_14d"] = [dict(zip(cols, r)) for r in cur.fetchall()]

    cur.execute(
        """
        select left(dedupe_key, 48) as dedupe, count(*) as n
        from public.user_notifications
        where created_at > now() - interval '14 days'
          and kind = 'reservation_pending_buyer'
        group by 1
        having count(*) > 1
        order by n desc
        limit 20
        """
    )
    cols = [d[0] for d in cur.description]
    report["notif_buyer_dup_dedupe"] = [dict(zip(cols, r)) for r in cur.fetchall()]

    env = {}
    for ln in (ROOT / "tool" / "live_ops_production.env").read_text(encoding="utf-8").splitlines():
        if "=" in ln and not ln.strip().startswith("#"):
            k, v = ln.split("=", 1)
            env[k.strip()] = v.strip()
    url = env["SUPABASE_URL"].rstrip("/")
    anon = env["SUPABASE_ANON_KEY"]
    for fn in (
        "zip1442-secret-probe",
        "_zip143_secret_probe",
        "zip143-secret-probe",
        "ops-secret-probe",
    ):
        req = urllib.request.Request(
            f"{url}/functions/v1/{fn}",
            data=b'{"probe_token":"zip1442-e2e-20261104"}',
            headers={
                "Authorization": f"Bearer {anon}",
                "apikey": anon,
                "Content-Type": "application/json",
            },
            method="POST",
        )
        try:
            with urllib.request.urlopen(req, timeout=20) as resp:
                body = resp.read().decode("utf-8", errors="replace")[:300]
                report["edge_probes"][fn] = {
                    "http": resp.status,
                    "body_prefix": body[:120],
                    "has_sk_test": "sk_test" in body,
                }
        except urllib.error.HTTPError as e:
            report["edge_probes"][fn] = {
                "http": e.code,
                "body_prefix": e.read().decode("utf-8", errors="replace")[:120],
            }
        except Exception as e:
            report["edge_probes"][fn] = {"error": str(e)[:200]}

    out = OUT / "05_ops_edge_n04_notifs.json"
    out.write_text(json.dumps(report, indent=2, ensure_ascii=False, default=str), encoding="utf-8")
    print(json.dumps(report, indent=2, ensure_ascii=False, default=str)[:5000])
    cur.close()
    conn.close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
